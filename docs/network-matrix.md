# Network matrix

| From | To | Protocol | Port | Purpose |
|---|---|---|---|---|
| Windows client (Forms runtime) | Oracle 8i database | SQL*Net over TCP | 1521 | Forms queries and PL/SQL calls |
| Database administrator | Oracle 8i database | SQL*Net over TCP | 1521 | Install and maintenance (not the app) |

No other ports are required. Unverified: the listener configuration on the target site.
