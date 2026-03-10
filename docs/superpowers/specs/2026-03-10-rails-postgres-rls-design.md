# Rails + PostgreSQL RLS 検証サンドボックス — 設計ドキュメント

**作成日:** 2026-03-10
**目的:** PostgreSQL の Row Level Security (RLS) を Rails から利用する際の動作を学習・実験するサンドボックス実装

---

## 概要

- Rails 新規プロジェクト（`rls_sandbox`）として作成
- PostgreSQL の `current_setting` 方式で RLS コンテキストを制御
- 単一 DB ユーザーで接続し、`SET LOCAL` でセッション変数をセット
- `companies` + `users` + `posts` の 3 テーブルでマルチテナント分離を検証
- Rake タスクで JOIN 時の挙動を含む各シナリオを確認

---

## アーキテクチャ

### ディレクトリ構成

```
rls_sandbox/
├── app/
│   ├── controllers/
│   │   ├── application_controller.rb
│   │   ├── concerns/
│   │   │   └── rls_concern.rb
│   │   └── posts_controller.rb
│   ├── models/
│   │   ├── application_record.rb
│   │   ├── company.rb
│   │   ├── user.rb
│   │   └── post.rb
│   └── services/
│       └── rls_session_service.rb
├── db/
│   └── migrate/
│       ├── ..._create_companies.rb
│       ├── ..._create_users.rb
│       ├── ..._create_posts.rb
│       └── ..._enable_rls_policies.rb
└── lib/
    └── tasks/
        └── rls_verify.rake
```

### データフロー

```
Request
  └─ ApplicationController (include RlsConcern)
       └─ around_action :set_rls_context
            └─ RlsSessionService.with_rls(user_id:, company_id:)
                 └─ ApplicationRecord.transaction do
                      SET LOCAL app.current_user_id = '{id}'
                      SET LOCAL app.current_company_id = '{id}'
                      yield  ← コントローラーアクション実行
                    end  ← トランザクション終了で SET LOCAL 自動リセット
```

---

## データモデル

### テーブル定義

| テーブル | カラム | 備考 |
|---|---|---|
| `companies` | `id`, `name`, `timestamps` | テナント単位 |
| `users` | `id`, `name`, `company_id`, `timestamps` | テナントに属するユーザー |
| `posts` | `id`, `title`, `body`, `user_id`, `timestamps` | ユーザーが作成したコンテンツ |

### RLS ポリシー定義

| テーブル | ポリシー名 | 条件 |
|---|---|---|
| `companies` | `company_isolation` | `id = current_setting('app.current_company_id', true)::int` |
| `users` | `user_isolation` | `company_id = current_setting('app.current_company_id', true)::int` |
| `posts` | `post_isolation` | `user_id IN (SELECT id FROM users WHERE company_id = current_setting('app.current_company_id', true)::int)` |

全テーブルに `ENABLE ROW LEVEL SECURITY` + `FORCE ROW LEVEL SECURITY` を適用。

---

## コンポーネント詳細

### RlsSessionService

```ruby
# app/services/rls_session_service.rb
class RlsSessionService
  def self.with_rls(user_id:, company_id:, &block)
    raise ArgumentError, "user_id is required" if user_id.blank?
    raise ArgumentError, "company_id is required" if company_id.blank?

    ApplicationRecord.transaction do
      conn = ApplicationRecord.connection
      conn.execute("SET LOCAL app.current_user_id = #{user_id.to_i}")
      conn.execute("SET LOCAL app.current_company_id = #{company_id.to_i}")
      block.call
    end
  end
end
```

- `to_i` による SQL injection 対策
- トランザクション終了で `SET LOCAL` は自動リセット（コネクションプール安全）
- Rake タスク・RSpec からも直接呼び出し可能

### RlsConcern

```ruby
# app/controllers/concerns/rls_concern.rb
module RlsConcern
  extend ActiveSupport::Concern

  included do
    around_action :set_rls_context
  end

  private

  # サンドボックス: X-User-Id / X-Company-Id ヘッダーから取得
  # 本番: current_user.id / current_user.company_id に置き換える
  def set_rls_context
    user_id = request.headers['X-User-Id']
    company_id = request.headers['X-Company-Id']

    return yield if user_id.blank? || company_id.blank?

    RlsSessionService.with_rls(user_id: user_id, company_id: company_id) { yield }
  end
end
```

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  include RlsConcern
end
```

### マイグレーション（RLS ポリシー）

```ruby
class EnableRlsPolicies < ActiveRecord::Migration[7.1]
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
```

---

## Rake タスク（検証シナリオ）

```ruby
# lib/tasks/rls_verify.rake
namespace :rls do
  desc "RLS 基本動作確認: テナント分離"
  task verify_isolation: :environment do
    RlsSessionService.with_rls(user_id: 1, company_id: 1) do
      puts "Company A posts: #{Post.all.map(&:title).inspect}"
    end
    RlsSessionService.with_rls(user_id: 3, company_id: 2) do
      puts "Company B posts: #{Post.all.map(&:title).inspect}"
    end
  end

  desc "RLS JOINs 検証: posts JOIN users"
  task verify_joins: :environment do
    RlsSessionService.with_rls(user_id: 1, company_id: 1) do
      results = Post.joins(:user).select("posts.title, users.name")
      puts results.map { |r| "#{r.title} / #{r.name}" }.inspect
    end
  end

  desc "RLS バイパス確認: コンテキストなしで全件 0 件になること"
  task verify_bypass: :environment do
    puts "Posts without RLS context: #{Post.count}"
  end
end
```

---

## エラーハンドリング

| シナリオ | 挙動 |
|---|---|
| `current_setting` 未設定 | ポリシーが `NULL = NULL` となり全件 0 件（安全側フェイル） |
| `current_user` が nil | `around_action` をスキップして yield（認証前エンドポイント対応） |
| `user_id` / `company_id` が blank | `ArgumentError` を raise |

---

## テスト方針

- **RSpec** で `RlsSessionService` の単体テストを記述
  - company_a コンテキストで company_b のデータが取得できないことを確認
  - JOIN 時も分離が効くことを確認
- **Rake タスク** でシードデータを使ったシナリオ検証

### Rake タスク検証マトリクス

| タスク | 検証内容 |
|---|---|
| `rls:verify_isolation` | テナント A のコンテキストで B のデータが見えない |
| `rls:verify_joins` | `posts JOIN users` でも分離が効く |
| `rls:verify_bypass` | RLS コンテキストなしで全件 0 件 |

---

## JOINs 挙動の注意点

`Post.joins(:user)` のクエリでは：

1. `posts` の RLS ポリシー（`user_id IN (SELECT id FROM users WHERE ...)`）が適用される
2. そのサブクエリ内の `users` テーブルにも独立した RLS ポリシーが適用される
3. 結果として **二重にフィルタ**されるため、`verify_joins` タスクでこの挙動を観察する

---

## 実装対象外（スコープ外）

- 認証機能（Devise 等）の実装（`current_user` はスタブ／直接代入で代替）
- INSERT/UPDATE/DELETE の RLS ポリシー（SELECT のみ検証）
- BYPASSRLS ロールの設定（superuser での確認のみ）
