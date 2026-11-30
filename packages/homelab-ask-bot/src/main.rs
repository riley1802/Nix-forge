//! homelab-ask-bot: a Discord DM bridge for the "Ask my homelab" n8n workflow.
//!
//! What it does, and nothing more:
//! 1. Connects to Discord's gateway (outbound only, no open ports).
//! 2. Ignores every message except a direct message from one Discord user ID.
//! 3. POSTs that message to an n8n webhook on this computer and waits.
//! 4. Replies in the same DM with n8n's answer.
//!
//! `homelab-ask-bot --ask "question"` skips Discord and prints n8n's answer,
//! to test the n8n half on its own (needs only the ask-key credential).
//!
//! It never reads servers or channels, never runs commands, and holds no
//! permission beyond sending DMs. Secrets come from systemd credentials
//! (files in $CREDENTIALS_DIRECTORY) and are never logged.

use std::{env, fs, path::PathBuf, time::Duration};

use serde::{Deserialize, Serialize};
use twilight_gateway::{Event, EventTypeFlags, Intents, Shard, ShardId, StreamExt as _};
use twilight_http::Client as Discord;
use twilight_model::{
    channel::{Message, message::AllowedMentions},
    id::{Id, marker::UserMarker},
};

/// Discord's limit for one message.
const DISCORD_MAX: usize = 2000;
/// Inkling can think for a while; give up after this long.
const ANSWER_TIMEOUT: Duration = Duration::from_secs(600);
/// Discord's "typing" indicator lasts about 10 seconds.
const TYPING_EVERY: Duration = Duration::from_secs(8);

#[derive(Serialize)]
struct Ask<'a> {
    question: &'a str,
    message_id: String,
}

#[derive(Deserialize)]
struct Answer {
    answer: String,
}

struct Settings {
    token: String,
    allowed_user: Id<UserMarker>,
    ask_key: String,
    webhook_url: String,
}

/// Reads one systemd credential, or a file named by an environment variable
/// when testing outside systemd (HOMELAB_ASK_BOT_<NAME>_FILE).
fn secret(name: &str) -> Result<String, String> {
    let env_name = format!("HOMELAB_ASK_BOT_{}_FILE", name.to_uppercase().replace('-', "_"));
    let path = match env::var_os(&env_name) {
        Some(p) => PathBuf::from(p),
        None => {
            let dir = env::var_os("CREDENTIALS_DIRECTORY")
                .ok_or_else(|| format!("no CREDENTIALS_DIRECTORY and no {env_name}"))?;
            PathBuf::from(dir).join(name)
        }
    };
    let value = fs::read_to_string(&path).map_err(|e| format!("cannot read credential {name}: {e}"))?;
    let value = value.trim().to_owned();
    if value.is_empty() {
        return Err(format!("credential {name} is empty"));
    }
    Ok(value)
}

fn load_settings() -> Result<Settings, String> {
    let allowed: u64 = secret("allowed-user-id")?
        .parse()
        .map_err(|_| "allowed-user-id must be a number (your Discord user ID)".to_owned())?;
    let allowed_user = Id::new_checked(allowed).ok_or("allowed-user-id cannot be 0")?;
    let webhook_url = webhook_url()?;
    Ok(Settings {
        token: secret("discord-token")?,
        allowed_user,
        ask_key: secret("ask-key")?,
        webhook_url,
    })
}

/// Splits text into Discord-sized pieces on line breaks where possible.
fn chunks(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    for line in text.split_inclusive('\n') {
        let mut line = line;
        while !line.is_empty() {
            let room = DISCORD_MAX - cur.chars().count();
            if line.chars().count() <= room {
                cur.push_str(line);
                break;
            }
            if !cur.is_empty() {
                out.push(std::mem::take(&mut cur));
                continue;
            }
            let cut = line.char_indices().nth(DISCORD_MAX).map_or(line.len(), |(i, _)| i);
            out.push(line[..cut].to_owned());
            line = &line[cut..];
        }
    }
    if !cur.trim().is_empty() {
        out.push(cur);
    }
    if out.is_empty() {
        out.push("(empty answer)".to_owned());
    }
    out
}

fn webhook_url() -> Result<String, String> {
    let url = env::var("ASK_WEBHOOK_URL")
        .unwrap_or_else(|_| "http://127.0.0.1:5678/webhook/ask-homelab".to_owned());
    if !url.starts_with("http://127.0.0.1:") && !url.starts_with("http://localhost:") {
        return Err("ASK_WEBHOOK_URL must point at this computer (http://127.0.0.1:...)".to_owned());
    }
    Ok(url)
}

async fn ask_n8n(http: &reqwest::Client, url: &str, ask_key: &str, question: &str, message_id: String) -> String {
    let body = Ask { question, message_id };
    let resp = http
        .post(url)
        .header("X-Ask-Key", ask_key)
        .json(&body)
        .timeout(ANSWER_TIMEOUT)
        .send()
        .await;
    match resp {
        Err(e) if e.is_timeout() => "I gave up after 10 minutes without an answer from n8n.".to_owned(),
        Err(e) => {
            eprintln!("n8n request failed: {e}");
            "I couldn't reach n8n on the desktop. Is n8n running?".to_owned()
        }
        Ok(r) if !r.status().is_success() => {
            eprintln!("n8n answered HTTP {}", r.status());
            format!("n8n answered with an error (HTTP {}). Check the Ask My Homelab executions in n8n.", r.status().as_u16())
        }
        Ok(r) => match r.json::<Answer>().await {
            Ok(a) => a.answer,
            Err(e) => {
                eprintln!("n8n answer was not {{\"answer\": ...}}: {e}");
                "n8n answered, but not in the expected shape.".to_owned()
            }
        },
    }
}

async fn handle(discord: &Discord, http: &reqwest::Client, s: &Settings, msg: Message) {
    // Keep "typing..." showing while n8n and Inkling work.
    let typing = {
        let channel = msg.channel_id;
        let token = s.token.clone();
        tokio::spawn(async move {
            let d = Discord::new(token);
            loop {
                let _ = d.create_typing_trigger(channel).await;
                tokio::time::sleep(TYPING_EVERY).await;
            }
        })
    };
    let answer = ask_n8n(http, &s.webhook_url, &s.ask_key, &msg.content, msg.id.to_string()).await;
    typing.abort();

    // No pings: the answer can quote text that looks like @everyone.
    let no_mentions = AllowedMentions::default();
    for (i, part) in chunks(&answer).iter().enumerate() {
        let mut req = discord.create_message(msg.channel_id).content(part).allowed_mentions(Some(&no_mentions));
        if i == 0 {
            req = req.reply(msg.id);
        }
        if let Err(e) = req.await {
            eprintln!("could not post the answer to Discord: {e}");
            break;
        }
    }
    eprintln!("answered message {} ({} chars)", msg.id, answer.len());
}

#[tokio::main]
async fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() == 3 && args[1] == "--ask" {
        let run = || -> Result<(String, String), String> { Ok((webhook_url()?, secret("ask-key")?)) };
        match run() {
            Ok((url, key)) => {
                let http = reqwest::Client::builder().no_proxy().build().expect("build HTTP client");
                println!("{}", ask_n8n(&http, &url, &key, &args[2], "cli-test".to_owned()).await);
                return;
            }
            Err(e) => {
                eprintln!("homelab-ask-bot: {e}");
                std::process::exit(2);
            }
        }
    }
    let settings = match load_settings() {
        Ok(s) => Box::leak(Box::new(s)) as &'static Settings,
        Err(e) => {
            eprintln!("homelab-ask-bot: {e}");
            std::process::exit(2);
        }
    };
    rustls::crypto::ring::default_provider()
        .install_default()
        .expect("install rustls crypto provider");

    let discord: &'static Discord = Box::leak(Box::new(Discord::new(settings.token.clone())));
    let http: &'static reqwest::Client = Box::leak(Box::new(
        reqwest::Client::builder().no_proxy().build().expect("build HTTP client"),
    ));

    // DIRECT_MESSAGES only. Message text in DMs to the bot arrives without
    // the privileged MESSAGE_CONTENT intent.
    let mut shard = Shard::new(ShardId::ONE, settings.token.clone(), Intents::DIRECT_MESSAGES);
    eprintln!("homelab-ask-bot started; forwarding DMs from user {} to {}", settings.allowed_user, settings.webhook_url);

    while let Some(item) = shard.next_event(EventTypeFlags::READY | EventTypeFlags::MESSAGE_CREATE).await {
        let event = match item {
            Ok(event) => event,
            Err(e) => {
                eprintln!("gateway error (reconnecting): {e}");
                continue;
            }
        };
        match event {
            Event::Ready(r) => eprintln!("connected to Discord as {}", r.user.name),
            Event::MessageCreate(m) => {
                let msg = m.message;
                // Only DMs (no guild), only the allowed person, never other bots.
                if msg.guild_id.is_some() || msg.author.bot {
                    continue;
                }
                if msg.author.id != settings.allowed_user {
                    eprintln!("ignored a DM from another user ({})", msg.author.id);
                    continue;
                }
                if msg.content.trim().is_empty() {
                    continue;
                }
                tokio::spawn(handle(discord, http, settings, msg));
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::chunks;

    #[test]
    fn short_text_is_one_chunk() {
        assert_eq!(chunks("hello"), vec!["hello".to_owned()]);
    }

    #[test]
    fn long_text_splits_under_the_limit() {
        let text = "line\n".repeat(1000);
        let parts = chunks(&text);
        assert!(parts.len() > 1);
        assert!(parts.iter().all(|p| p.chars().count() <= 2000));
        assert_eq!(parts.concat(), text);
    }

    #[test]
    fn one_huge_line_is_cut() {
        let text = "x".repeat(4500);
        let parts = chunks(&text);
        assert_eq!(parts.len(), 3);
        assert!(parts.iter().all(|p| p.chars().count() <= 2000));
    }
}
