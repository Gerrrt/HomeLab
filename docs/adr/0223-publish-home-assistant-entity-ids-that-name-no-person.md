# ADR-0223: Publish Home Assistant entity IDs that name no person

**Status:** Accepted · 2026-12 · narrows
[ADR-0119](0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)
decision 3

## Context

[ADR-0119](0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)
decision 3 says the wall page's names, calendars, places and entity IDs live
in `secrets/sensitive.sops.yaml`. The page as built does not do that. Its
Caddyfile names each Home Assistant entity it reads, one route per entity:
the weather, the alarm's mode, four door contacts, two window contacts,
whether the house is empty, the thermostat, and the `wall_*` template
sensors the page's own packages define. `docs/security.md` lists the same
entities in prose. The audit of 2026-12-21 found the two disagreeing.

An entity ID here is a name such as `binary_sensor.front_door` or
`climate.thermostat`. It says a sensor exists. It does not carry the
sensor's state, which stays behind Caddy and the `wall` user's token, and it
names no person.

## Decision

1. **An entity ID that names no person, no person's room and no place
   outside the house may be committed.** Door and window contacts named by
   the door, the thermostat, the alarm's mode, the weather and the page's own
   template sensors are in this class.
2. **Anything that does is still kept in SOPS, as ADR-0119 said.** That
   covers an entity named for a person or a child's room, a calendar, a
   tracked device and a place: the values the template sensors read and
   summarise, not the sensors' names.
3. **`docs/security.md`'s section on what this repository does not publish
   still governs.** Its camera-to-room rule is the test for anything
   borderline: a name that tells someone outside the house which door a
   camera or sensor watches, in a way that helps them approach the house,
   stays out.

## Consequences

- The Caddyfile and `security.md` already match this record; nothing moves.
- The published names say which external doors and windows have contacts.
  That is accepted: a house with an alarm is expected to have a contact on
  each external door, and what each one reads now is not published.
- A new wall-page entity is checked against this record when it is added.
  Nothing checks it in code.

## Alternatives considered

- **Move the entity IDs into SOPS, as ADR-0119 wrote.** Each route in the
  Caddyfile would be templated from an encrypted list, so the file that
  defines what the page can read would stop being readable in the
  repository. It would hide names that identify no one, at the cost of the
  review that keeps the page's reach small.
- **Publish everything, calendars and places included.** Rejected: those
  are the household's details ADR-0119 set out to keep private.
