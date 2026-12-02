\getenv app_password APP_DB_PASSWORD
CREATE ROLE feedhanjum LOGIN PASSWORD :'app_password';
ALTER DATABASE feedhanjum OWNER TO feedhanjum;
