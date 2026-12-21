# Arigato Play

Cross-platform anime streaming and discovery application built with **Flutter** (Web, Android, Windows) and a modular **Node.js / Express** backend powered by **PostgreSQL (Supabase)**, **AniList**, **TMDB**, **Fanart.tv**, and **Groq AI**.

## Key Features

- **Multi-Platform Client (Flutter):** Unified UI across Web, Android, and desktop targets with `kk`, `ru`, and `en` interface localization and display-layer title/description support.
- **Catalog & Strict ID Matching:** Uses AniList IDs as the primary catalog key with validation guards to keep TV shows/non-anime entries out of feeds and fallback poster/backdrop resolution.
- **Multi-Source Playback & AniSkip:** Supports ad-free streaming integrations (such as AniLibria, AnimeVost, and sub/dub sources via backend proxy) alongside opening/ending skip endpoints.
- **Per-User Library & Watch Progress:** Stores bookmarks, watch status, episodes, voiceover selection, and resume timestamps isolated by `user_id` (with auto-completion rules near the end of an episode/movie).
- **Notifications & Issue Reporting:** Delivers broadcast and episode-related notifications with per-user read/dismiss state, plus in-player video error reports.
- **AI Assistant:** Context-aware anime helper backed by Groq chat models with role/plan-based limits (unlimited for admins) and off-topic filtering.
- **Admin Panel (`/admin`):** Sidebar-based SPA protected by JWT authentication and `ADMIN_EMAIL` / `role = 'admin'` for managing users, subscriptions, reports, and notifications.

## Tech Stack

- **Frontend:** Flutter (Dart), `lib/`, `assets/`, `web/`, `windows/`, `android/`
- **Backend:** Node.js, Express (`backend/server.js`, `backend/src/`), bundled web build at `backend/public/app/`
- **Database:** PostgreSQL (Supabase) with 4 core tables: `users`, `user_library`, `notifications`, `video_reports`
- **External APIs & Services:** AniList GraphQL, TMDB, Fanart.tv, Groq API, Render (hosting), UptimeRobot (health monitoring)

## Project Structure

```text
.
├── android/            # Android project configuration
├── assets/             # App icons, images, and localization JSONs (kk, ru, en)
├── backend/
│   ├── public/         # Admin SPA (admin.html) and compiled Flutter Web app
│   ├── src/            # Aggregator, catalog, artwork, sources, DB & translator modules
│   └── server.js       # Express API, static hosting, auth & admin routes
├── lib/                # Flutter screens, models, repositories, services & widgets
├── test/               # Smoke and widget tests
├── web/                # Web entry files
└── windows/            # Windows desktop runner
