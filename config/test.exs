import Config

config :logger, level: :warning

# Only the :integration tests start the Repo; unit tests never touch a database.
config :bot_army_rss_polling, BotArmyRssPolling.Repo,
  database: System.get_env("BOT_ARMY_RSS_POLLING_DB_NAME", "bot_army_rss_polling_test"),
  hostname: System.get_env("BOT_ARMY_RSS_POLLING_DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("BOT_ARMY_RSS_POLLING_DB_PORT", "5432")),
  username: System.get_env("BOT_ARMY_RSS_POLLING_DB_USER", "postgres"),
  password: System.get_env("BOT_ARMY_RSS_POLLING_DB_PASSWORD", "postgres"),
  pool_size: 2
