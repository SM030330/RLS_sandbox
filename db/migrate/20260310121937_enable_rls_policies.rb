class EnableRlsPolicies < ActiveRecord::Migration[8.0]
  def up
    # companies
    execute "ALTER TABLE companies ENABLE ROW LEVEL SECURITY"
    execute "ALTER TABLE companies FORCE ROW LEVEL SECURITY"
    execute <<~SQL
      CREATE POLICY company_isolation ON companies
        USING (id = current_setting('app.current_company_id', true)::int)
    SQL

    # users
    execute "ALTER TABLE users ENABLE ROW LEVEL SECURITY"
    execute "ALTER TABLE users FORCE ROW LEVEL SECURITY"
    execute <<~SQL
      CREATE POLICY user_isolation ON users
        USING (company_id = current_setting('app.current_company_id', true)::int)
    SQL

    # posts
    execute "ALTER TABLE posts ENABLE ROW LEVEL SECURITY"
    execute "ALTER TABLE posts FORCE ROW LEVEL SECURITY"
    execute <<~SQL
      CREATE POLICY post_isolation ON posts
        USING (
          user_id IN (
            SELECT id FROM users
            WHERE company_id = current_setting('app.current_company_id', true)::int
          )
        )
    SQL
  end

  def down
    %w[companies users posts].each do |table|
      execute "DROP POLICY IF EXISTS #{table.singularize}_isolation ON #{table}"
      execute "ALTER TABLE #{table} DISABLE ROW LEVEL SECURITY"
    end
  end
end
