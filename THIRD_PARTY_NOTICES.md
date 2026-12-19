# Third-Party Notices

Simple Podcast Manager includes third-party software and can work with optional third-party tools. These components are licensed separately from Simple Podcast Manager.

## FeedKit

FeedKit is used for RSS feed parsing.

- Project: https://github.com/nmdias/FeedKit
- License: MIT. See `FeedKit-LICENSE.txt` in the app’s Contents/Resources directory for complete notices.

## Sparkle

Sparkle is used for in-app updates in installed macOS builds.

- Project: https://sparkle-project.org/
- Source: https://github.com/sparkle-project/Sparkle
- License: MIT. See `Sparkle-LICENSE.txt` in the app’s Contents/Resources directory for complete notices.

## GRDB

GRDB provides the Swift interface to the SQLite library included with macOS.

- Project: https://github.com/groue/GRDB.swift
- License: MIT. See `GRDB.swift-LICENSE.txt` in the app’s Contents/Resources directory for complete notices.

## FFmpeg

Simple Podcast Manager does not include FFmpeg. It can invoke a user-installed `ffmpeg` executable to convert non-MP3 audio.

- Project: https://ffmpeg.org/
- License: FFmpeg is licensed under LGPL 2.1+ by default. Some builds can be GPL or non-redistributable depending on configuration.

Simple Podcast Manager runs FFmpeg as an external process and does not link FFmpeg libraries into the app.
