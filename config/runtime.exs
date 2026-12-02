import Config

# Runs when the VM starts. Salt writes the bot's settings (including RSS_FEEDS_JSON) to
# /etc/bot_army/rss_polling.config.exs, not to the environment, so load that file here
# and make its values visible to ConfigLoader.get/2.
if config_env() != :test do
  config_data = BotArmyLibraryRuntime.ConfigLoader.load_config()
  Application.put_env(:bot_army_library_runtime, :config_data, config_data)

  alias BotArmyLibraryRuntime.Ecto.RuntimeDbConfig

  db_config =
    RuntimeDbConfig.resolve("BOT_ARMY_RSS_POLLING", database: "ergon_rss_polling", port: 30006)

  config :bot_army_rss_polling,
         BotArmyRssPolling.Repo,
         Keyword.merge(db_config,
           pool_size: RuntimeDbConfig.pool_size("BOT_ARMY_RSS_POLLING", 3),
           ssl: false
         )
end
