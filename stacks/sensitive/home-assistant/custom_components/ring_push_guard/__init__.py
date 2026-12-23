"""Keep the Ring integration's push receiver alive (ADR-0110).

``fcm_patch`` holds the one patch left: firebase_messaging 0.4.5 misreads some
Ring pushes' Web Push headers and shuts the push client down, and from then on
no Ring motion or doorbell event reaches Home Assistant until the integration
restarts. It is gated on that library's version, and retires when a fixed
firebase-messaging reaches Home Assistant (#1383). This component and its
package go with it.

A second patch, for ring_doorbell 0.9.14's parser (ADR-0101), retired when
Home Assistant moved to 0.11.1, which reads a push without a ``ding.id``
itself (#1240).
"""

from __future__ import annotations

import logging

from homeassistant.config_entries import ConfigEntryState
from homeassistant.core import HomeAssistant
from homeassistant.helpers.typing import ConfigType

from . import fcm_patch

DOMAIN = "ring_push_guard"
_RELOAD_STATES = frozenset(
    {
        ConfigEntryState.LOADED,
        ConfigEntryState.SETUP_IN_PROGRESS,
        ConfigEntryState.SETUP_RETRY,
    }
)

_LOGGER = logging.getLogger(__name__)


async def async_setup(hass: HomeAssistant, config: ConfigType) -> bool:
    """Apply the patch, and restart a Ring listener that started before it."""
    if not await hass.async_add_executor_job(fcm_patch.apply_patch):
        return True
    # If Ring has set up, or is setting up, its listener may already have met
    # a push it misreads and stopped: Ring starts it during platform setup,
    # while the entry still reads SETUP_IN_PROGRESS. Patching does not restart
    # a stopped receiver, so the entry is reloaded once. async_reload takes
    # the entry's setup lock, so a reload asked for during setup waits for it
    # and then runs. An entry not started yet needs nothing: it will start
    # with the patch already in place.
    for entry in hass.config_entries.async_entries("ring"):
        if entry.state in _RELOAD_STATES:
            _LOGGER.info("Reloading the Ring integration so its listener uses the patch")
            hass.async_create_task(hass.config_entries.async_reload(entry.entry_id))
    return True
