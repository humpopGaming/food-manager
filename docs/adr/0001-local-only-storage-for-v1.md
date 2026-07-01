# Local-only storage for v1

The app stores all data on-device (SQLite) with no backend API or real-time sync for v1. The existing .NET API and SignalR infrastructure is retained in the codebase but not used.

We chose this because shipping a standalone APK requires no server to host or maintain, removes a whole class of connectivity failures, and gets the app onto the Play Store faster. Sync and sharing — which genuinely require a backend — are post-v1 features. Reintroducing the backend at that point is straightforward because the code is preserved.

## Considered Options

- Keep the existing .NET API + SignalR backend: ruled out because it requires a hosted server from day one, adding cost and operational complexity before there are any users.
