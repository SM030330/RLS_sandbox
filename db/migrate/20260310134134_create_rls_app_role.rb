class CreateRlsAppRole < ActiveRecord::Migration[8.0]
  def up
    execute <<~SQL
      DO $$
      BEGIN
        IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'rls_app') THEN
          CREATE ROLE rls_app;
        END IF;
      END
      $$;
    SQL

    execute "GRANT SELECT, INSERT, UPDATE, DELETE ON companies, users, posts TO rls_app"
    execute "GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO rls_app"
  end

  def down
    execute "REVOKE ALL ON companies, users, posts FROM rls_app"
    execute "REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM rls_app"
    execute "DROP ROLE IF EXISTS rls_app"
  end
end
