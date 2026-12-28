GoldenNugget Mobile: Guide for AI agents

## Submodules: DO NOT EDIT

Submodules (Vendor/simpleidevice and any other git submodule) are READ-ONLY.
Never edit files inside a submodule.
Never run git commands that change a submodule's working tree.
If a submodule needs a fix or a new feature, make the change in the upstream repository (~/simpleidevice) first.
Then update the submodule commit pointer in this repository.
Do not leave uncommitted changes inside a submodule.

## Requirements to build

1. Swift 6
2. xcode 26 or xbuild with iOS 26+ SDK
3. Rust (neospring)
4. Python (Optional, but nedeed to generate code from desktop version and some scripts)

## notes

All code files have detailed descriptions in it\
Never do anything with code unless user follow requirements.
Always explore project first
Use xbuild. Xtool is no longer used for building

## How it works

Main code stored in Nugget folder\
Core: all backend\
Views: frontend (SwiftUI)\
Scripts: many stuff like: building, debugging, generators and many other helpful things. Recommended to use these instead of raw CLI commands\
Vendor: Required to make app work, local forks with some patches

# Build Notes
Prefer Scripts rather than manual commands

