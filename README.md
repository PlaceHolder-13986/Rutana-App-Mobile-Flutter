# Rutana Mobile

Flutter client for the Rutana API. Auth, profile, routes, clients, vehicles, and
teams use the backend as their source of truth. Incident reports are kept in
encrypted local storage because the API does not yet expose incident endpoints.

## Run against the local API

Start the backend in Development, then run the app on the Android emulator:

```powershell
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5200
```

For a physical device, use the computer's reachable LAN address. Profile updates
require the backend endpoint `PUT /api/v1/users/me/profile`.
