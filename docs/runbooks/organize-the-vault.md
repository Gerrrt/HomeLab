# Runbook: Organize the vault

Lay out what Vaultwarden holds so that each item has one place to live and
each person sees what they should: folders for filing, one organization with
collections for sharing. Written after a bulk import left everything in
"No folder" and the difference between a folder, a collection and `/admin`
was the thing in the way.

**Target:** the Vaultwarden web vault at `https://vaultwarden.matrix.elysium`
**Time:** ~30 minutes for the structure; the import's triage takes as long as
the import is big, and can be done in sittings
**Needs:** the operator's account and its second factor, and the second
member's account for step 4
**Reversible:** the encrypted export from step 0 restores every item's
fields, but not file attachments; those come back only from a
`vaultwarden-data` set. A folder or collection can be deleted at any time,
but moving an item into the organization cannot be undone in place (step 5)

---

## Why this exists

Bitwarden's clients use four words for three different things, and two of
them look like the same thing:

| Thing | What it is | Who sees it | Where it is managed |
| --- | --- | --- | --- |
| **Folder** | One person's filing: how *they* sort their view | Only that person, even when the item is shared | Web vault, app or extension |
| **Organization** | A shared vault that owns items instead of a person | Its members | Web vault → *New organization*, then that organization's *Admin Console* |
| **Collection** | A bucket inside an organization that decides **who can see** an item | The members granted it | The organization's Admin Console → *Collections* |
| **`/admin`** | Vaultwarden's own server page | Whoever holds the admin token | `https://vaultwarden.matrix.elysium/admin` |

Two rules settle most of the confusion:

1. **Collections are access; folders are layout.** A shared item still sits
   in one of your folders, and the other member can file the same item in a
   folder of theirs. Folders are never shared.
2. **`/admin` never touches items.** It invites accounts to the server,
   disables users and holds server settings, and it cannot see inside any
   vault. The organization's *Admin Console*, inside the web vault, is a
   different page with a similar name.

## The layout

One organization, `Household`. The operator is its **Owner** and the second
member a **User**:

| Collection | Holds | Second member |
| --- | --- | --- |
| `Shared/Everyday` | Streaming, shopping, travel and loyalty accounts used by both | Can edit |
| `Shared/Finance` | Joint banking, mortgage, insurance, utilities, taxes | Can edit |
| `Shared/Home` | Wi-Fi passwords, the alarm, Home Assistant's household login, appliance accounts | Can edit |
| `Shared/Documents` | Secure notes: policy numbers, identity-document details | Can edit |
| `Lab/Break-glass` | Only what the other member needs if the operator is unavailable: the firewall and the hosts' admin logins, and where the offline media are | Can view |

The operator's personal folders. A `/` in a name nests it:

- `Email & Identity` — mail and platform accounts, and their recovery codes
- `Finance` — accounts that are the operator's alone
- `Government & benefits`
- `Career` — training platforms, certification bodies, job boards
- `Health`, `Shopping`, `Social & Media`, `Utilities`
- `Homelab/Network` — the firewall, switches, access points, DNS
- `Homelab/Hosts` — SSH, BMCs, the hypervisor
- `Homelab/Services` — each service's admin login and API tokens
- `Homelab/Recovery` — second-factor recovery codes for lab accounts
- `Archive` — dead accounts, deleted after a review

The second member makes their own folders.

## 0. Back up first

1. Web vault → *Tools* → *Export vault* → `.json (Encrypted)`, *Password
   protected*. Keep the file offline. It is the undo for everything below
   except **attachments**, which no export includes.
2. If any item has an attachment, make sure a `vaultwarden-data` set newer
   than the import exists before deleting anything in step 2: the nightly
   sensitive-tier backup on `trinity` takes one, and
   [`restore-the-sensitive-tier.md`](restore-the-sensitive-tier.md) brings it
   back. Otherwise save the attachment to offline storage first.
3. **Delete the plaintext export the import was made from** (a CSV from
   another password manager or the browser), and every copy of it, then
   remove those files from the Trash for good. Delete only those files: the
   rest of Downloads and the Trash is not this runbook's business. The
   export holds every password in the clear.
4. Leave the source password manager as it is. See
   [What this vault is not](#what-this-vault-is-not).

## 1. Create the folders

Web vault → *Vaults* → the sidebar's *Folders* → **+**. Create the list
above. `Homelab/Network` appears nested under `Homelab`.

## 2. Sort the import

An import lands in *No folder*, so treat that as the inbox and work it down
in batches:

1. Search a keyword or domain, tick the results, then **⋮ → Move selected**
   to a folder.
2. Remove duplicates as you go: sort by name, and where an item appears twice
   keep the one with the newer password.
3. Anything unrecognised, or unused in years, goes to `Archive`.
4. Rename as you go to `Service – what it is` (`Bank – joint checking`), and
   check each login has its URI so autofill works.

Done when *No folder* is empty.

## 3. Create the organization and its collections

1. Web vault → **New organization**, named `Household`. Vaultwarden has no
   plan or seat limit, so the plan picker asks for nothing.
2. Switch to the organization's **Admin Console** → *Collections* → *New
   collection*, and create the five in the layout table.

## 4. Add the second member

1. The second member already has an account: Vaultwarden takes accounts by
   invitation from `/admin` only, because sign-up is off
   ([`stacks/sensitive/README.md`](../../stacks/sensitive/README.md#vaultwarden)).
2. Organization Admin Console → *Members* → **Invite member**: their address,
   role **User**, and the collections with the access in the table.
3. **Confirm them.** There is no SMTP, so no invitation mail is sent; once
   they have logged in, return to *Members* and choose **Confirm**. Until
   that happens the organization's key has not reached them and they see
   nothing. This is the step that gets missed.

## 5. Move shared items in

For each item both people use: open it → **⋮ → Move to organization** (or
tick several → *Move to organization*), choose `Household` and the
collection.

- **This goes one way.** The item now belongs to the organization, not to
  you. Getting it back out means cloning it and deleting the original.
- It stays in your folder. Folders still sort it for you.

## 6. Tidy what is left

- Web vault → *Tools* → *Reports*: reused passwords, weak passwords and
  inactive two-step login. Fix the email and finance accounts first.
- The two servers never sync. When a household account's password or second
  factor changes, change it in hosted Bitwarden in the same sitting, or the
  household's recovery copy goes stale while this vault looks right.
- A TOTP seed can go in an item's *Authenticator key* field, but not the
  second factor of the mail account that resets everything else. That one
  stays off this vault, so losing the vault does not also lose the way back
  in.

## Verify

- *No folder* shows no items.
- The second member, from their own device, sees exactly the five
  collections. They can edit `Shared/*`, can only view `Lab/Break-glass`,
  and see nothing from the operator's personal folders.
- Autofill works for one item from each collection.
- The export from step 0 is not empty and opens with its password.

## What this vault is not

[ADR-0023](../adr/0023-keep-the-household-recovery-path-outside-the-estate.md)
classes Vaultwarden as **Independent**: the household's own credentials are
recoverable without it, and the route that test passed on is hosted
Bitwarden, not this vault. Copies of household logins in the `Shared/*`
collections are a convenience. They do not replace hosted Bitwarden as the
household's recovery path, and an import into this vault is no reason to
empty the password manager it came from. Making this vault the household's
only copy would be a new ADR that supersedes ADR-0023's choice, not a
change made here.
