RSpec.configure do |config|
  config.before(:suite) do
    DatabaseCleaner.strategy = :transaction
    DatabaseCleaner.clean_with(:truncation)

    # Re-apply rls_app grants after schema load (structure.sql omits GRANT due to --no-privileges)
    conn = ActiveRecord::Base.connection
    conn.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON companies, users, posts TO rls_app")
    conn.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO rls_app")
  end

  config.around(:each) do |example|
    DatabaseCleaner.cleaning { example.run }
  end
end
