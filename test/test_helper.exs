ExUnit.configure(exclude: [:integration, :load, :nats_live])

ExUnit.start()

# Define Mox mocks for store and fetcher behaviours
Mox.defmock(BotArmyRssPolling.FeedStoreMock, for: BotArmyRssPolling.FeedStoreBehaviour)
Mox.defmock(BotArmyRssPolling.FeedFetcherMock, for: BotArmyRssPolling.FeedFetcherBehaviour)

# Use private mode so each test process can set its own expectations
Mox.set_mox_private()
