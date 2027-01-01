"""Connects Home Assistant to this desktop's ears, brain and voice, once.

It does what you would do by hand on the page: add Moonshine, Piper and Qwen4,
then pick them in the preferred voice assistant. It only acts while that
assistant has neither a speech-to-text nor a text-to-speech engine, so a choice
made on the page is never changed, now or after a restart.
"""

import asyncio
import logging

from homeassistant.components.assist_pipeline.pipeline import (
    async_get_pipeline,
    async_update_pipeline,
)
from homeassistant.config_entries import SOURCE_USER, ConfigEntry, ConfigEntryState
from homeassistant.const import CONF_PROMPT
from homeassistant.core import HomeAssistant
from homeassistant.data_entry_flow import FlowResultType
from homeassistant.exceptions import HomeAssistantError
from homeassistant.helpers import config_validation as cv, entity_registry as er
from homeassistant.helpers.start import async_at_started
from homeassistant.helpers.typing import ConfigType

DOMAIN = "voice_setup"
CONFIG_SCHEMA = cv.match_all  # modules/apps/voice/voice.nix writes it.
TRIES = 20
WAIT = 30
LOG = logging.getLogger(__name__)


async def async_setup(hass: HomeAssistant, config: ConfigType) -> bool:
    """Start once Home Assistant is up, in the background."""

    async def started(hass: HomeAssistant) -> None:
        hass.async_create_background_task(keep_trying(hass, config[DOMAIN]), DOMAIN)

    async_at_started(hass, started)
    return True


async def keep_trying(hass: HomeAssistant, want: dict) -> None:
    """The speech servers can need a while after a start."""
    for left in reversed(range(TRIES)):
        try:
            await connect(hass, want)
            return
        except HomeAssistantError as error:
            if not left:
                LOG.error("Gave up: %s. Restart Home Assistant to try again", error)
                return
            LOG.info("Not yet: %s", error)
        await asyncio.sleep(WAIT)


async def connect(hass: HomeAssistant, want: dict) -> None:
    pipeline = async_get_pipeline(hass)
    if pipeline.stt_engine or pipeline.tts_engine:
        return

    ears = await entry_for(hass, "wyoming", {"host": "127.0.0.1", "port": want["stt_port"]})
    voice = await entry_for(hass, "wyoming", {"host": "127.0.0.1", "port": want["tts_port"]})
    brain = await entry_for(
        hass, "llama_cpp", {"base_url": want["llm_url"]}, {"chat_model": want["llm_model"]}
    )
    for subentry in brain.subentries.values():
        if CONF_PROMPT not in subentry.data:
            hass.config_entries.async_update_subentry(
                brain, subentry, data={**subentry.data, CONF_PROMPT: want["prompt"]}
            )
    await hass.async_block_till_done()

    await async_update_pipeline(
        hass,
        pipeline,
        conversation_engine=entity_of(hass, brain, "conversation"),
        stt_engine=entity_of(hass, ears, "stt"),
        stt_language="en",
        tts_engine=entity_of(hass, voice, "tts"),
        tts_language=want["tts_language"],
        tts_voice=want["tts_voice"],
        prefer_local_intents=True,
    )
    LOG.warning("The voice assistant now uses Moonshine, Qwen4 and Piper")


async def entry_for(
    hass: HomeAssistant, domain: str, data: dict, then: dict | None = None
) -> ConfigEntry:
    """The connection with this data, added the way the page adds it."""

    def find() -> ConfigEntry | None:
        for entry in hass.config_entries.async_entries(domain):
            if data.items() <= entry.data.items():
                return entry
        return None

    if (entry := find()) is None:
        flow = hass.config_entries.flow
        result = await flow.async_init(domain, context={"source": SOURCE_USER}, data=data)
        if then and result["type"] is FlowResultType.FORM and result["step_id"] != "user":
            result = await flow.async_configure(result["flow_id"], then)
        if result["type"] is not FlowResultType.CREATE_ENTRY:
            if result["type"] is FlowResultType.FORM:
                flow.async_abort(result["flow_id"])
            raise HomeAssistantError(f"{domain} {data} didn't answer")
        entry = find()
    if entry is None or entry.state is not ConfigEntryState.LOADED:
        raise HomeAssistantError(f"{domain} {data} isn't loaded")
    return entry


def entity_of(hass: HomeAssistant, entry: ConfigEntry, kind: str) -> str:
    for entity in er.async_entries_for_config_entry(er.async_get(hass), entry.entry_id):
        if entity.domain == kind:
            return entity.entity_id
    raise HomeAssistantError(f"{entry.title} has no {kind} part")
