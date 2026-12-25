# Database Setup (PostgreSQL + PostGIS)

This directory contains the database setup configuration for PostgreSQL with PostGIS spatial extensions.

## Running with Docker Compose (Recommended)

1. Make sure Docker is running on your system.
2. From this directory, start the container:
   ```bash
   docker compose up -d
   ```
3. Check status and logs:
   ```bash
   docker compose ps
   docker compose logs -f
   ```
4. Stop the database:
   ```bash
   docker compose down
   ```

## Local Connection Details (Default)
- **Host:** `localhost`
- **Port:** `5432`
- **Username:** `postgres`
- **Password:** `postgres`
- **Database:** `saferoute_db`
- **Extensions Installed:** `postgis`, `postgis_topology`

## Verification Command
You can verify the PostGIS extension is installed and running by connecting via `psql`:
```bash
docker compose exec postgres psql -U postgres -d saferoute_db -c "SELECT postgis_full_version();"
```
