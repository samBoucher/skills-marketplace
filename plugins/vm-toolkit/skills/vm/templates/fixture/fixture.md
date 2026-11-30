---
name: @NAME@
description: <What it is and when it applies, as a skill's description: an agent reads only this to decide whether its test needs it. "A DVLS 2026.3 instance with two vaults and an admin account. Use when a test needs a Devolutions Server data source in RDM: sign-in, vault sync, entry permissions.">
url: <where it is, if it has one: https://lab-dvls.example.local/dvls>
products: <the products it is for, space-separated: rdm console>
access: <read-only | scratch> (read-only: use it, never change, add or delete anything in it; scratch: may change it)
---
<!-- A test fixture kept on this machine only (vmt fixture). Agents read this file: never put a secret in it.
Credentials go in secrets.env, next to it; an agent types one with app type --secret @NAME@.<KEY>. -->

# @NAME@

## Use

<How to reach it from the app, step by step: "In RDM, File > New data source > Devolutions Server; URL above; sign in
with --secret @NAME@.USERNAME and --secret @NAME@.PASSWORD.">

## What is in it

<What a tester finds there (vaults, entries, users), what not to touch, the network it needs. No secrets.>
