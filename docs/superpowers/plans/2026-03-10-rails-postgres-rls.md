# Rails + PostgreSQL RLS 検証サンドボックス 実装プラン

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** PostgreSQL の Row Level Security を Rails から `current_setting` + `SET LOCAL` 方式で制御するサンドボックスを構築し、マルチテナント分離・JOINs 時の挙動を Rake タスクと RSpec で検証できるようにする。

**Architecture:** `RlsSessionService.with_rls` がトランザクション内で `SET LOCAL` をセットし、`RlsConcern` が `around_action` でコントローラー全体に適用する。RLS ポリシーはマイグレーションで定義し、`FORCE ROW LEVEL SECURITY` により superuser を含む全接続に強制する。

**Tech Stack:** Ruby 3.x, Rails 7.1+, PostgreSQL 14+, RSpec, FactoryBot, database_cleaner-active_record

---

## File Map

| ファイル | 種別 | 責務 |
|---|---|---|
| `app/services/rls_session_service.rb` | 新規作成 | SET LOCAL をトランザクション内で実行するコアロジック |
| `app/controllers/concerns/rls_concern.rb` | 新規作成 | around_action でリクエスト全体に RLS を適用 |
| `app/controllers/application_controller.rb` | 修正 | RlsConcern を include + current_user スタブ |
| `app/controllers/posts_controller.rb` | 新規作成 | 検証用 index エンドポイント |
| `app/models/company.rb` | 新規作成 | テナント単位のモデル |
| `app/models/user.rb` | 新規作成 | company に属するユーザー |
| `app/models/post.rb` | 新規作成 | user に属するコンテンツ |
| `db/migrate/*_create_companies.rb` | 新規作成 | companies テーブル |
| `db/migrate/*_create_users.rb` | 新規作成 | users テーブル |
| `db/migrate/*_create_posts.rb` | 新規作成 | posts テーブル |
| `db/migrate/*_enable_rls_policies.rb` | 新規作成 | RLS 有効化 + ポリシー定義 |
| `db/seeds.rb` | 新規作成 | 検証用シードデータ（company A/B + users + posts） |
| `lib/tasks/rls_verify.rake` | 新規作成 | 検証シナリオ 3 本（isolation / joins / bypass） |
| `spec/services/rls_session_service_spec.rb` | 新規作成 | RlsSessionService の単体テスト |
| `spec/rails_helper.rb` | 修正 | database_cleaner 設定 + support ファイル require |

> **サンドボックス設計上の決定:** `RlsConcern` は本番では `current_user`（Devise 等）からテナント情報を取得するが、このサンドボックスでは認証実装を省略し `X-User-Id` / `X-Company-Id` HTTP ヘッダーで代替する。コントローラー層の TDD（request spec）はスコープ外とし、RlsSessionService の単体テストで RLS の正しさを担保する。

---

## Chunk 1: プロジェクト作成 & 依存関係

### Task 1: Rails プロジェクト新規作成

**Files:**
- Create: `rls_sandbox/` (rails new)

- [ ] **Step 1: Rails アプリを作成する**

```bash
cd /Users/shojimasaki/develop
rails new rls_sandbox --database=postgresql --skip-action-mailer --skip-action-mailbox --skip-action-text --skip-active-storage --skip-action-cable --skip-hotwire --skip-jbuilder
cd rls_sandbox
```

- [ ] **Step 2: Gemfile に RSpec・FactoryBot・database_cleaner を追加する**

`Gemfile` の `group :development, :test` ブロックに追記：

```ruby
group :development, :test do
  gem 'rspec-rails', '~> 6.0'
  gem 'factory_bot_rails'
  gem 'database_cleaner-active_record'
end
```

- [ ] **Step 3: bundle install を実行する**

```bash
bundle install
```

Expected: `Bundle complete!` のメッセージ

- [ ] **Step 4: RSpec をインストールする**

```bash
bundle exec rails generate rspec:install
```

Expected: `.rspec`, `spec/spec_helper.rb`, `spec/rails_helper.rb` が生成される

- [ ] **Step 5: database.yml を確認・修正する**

`config/database.yml` の `default` セクションが以下のようになっていることを確認（ローカル PostgreSQL に合わせて調整）：

```yaml
default: &default
  adapter: postgresql
  encoding: unicode
  pool: <%= ENV.fetch("RAILS_MAX_THREADS") { 5 } %>
  username: <%= ENV.fetch("DB_USERNAME", ENV["USER"]) %>
  password: <%= ENV.fetch("DB_PASSWORD", "") %>
  host: localhost
```

- [ ] **Step 6: DB を作成する**

```bash
bundle exec rails db:create
```

Expected: `Created database 'rls_sandbox_development'` と `rls_sandbox_test`

- [ ] **Step 7: コミットする**

```bash
git add .
git commit -m "chore: rails new with rspec and factory_bot"
```

---

## Chunk 2: マイグレーション & モデル

### Task 2: テーブル作成マイグレーション

**Files:**
- Create: `db/migrate/*_create_companies.rb`
- Create: `db/migrate/*_create_users.rb`
- Create: `db/migrate/*_create_posts.rb`

- [ ] **Step 1: マイグレーションを生成する**

```bash
bundle exec rails generate migration CreateCompanies name:string
bundle exec rails generate migration CreateUsers name:string company:references
bundle exec rails generate migration CreatePosts title:string body:text user:references
```

- [ ] **Step 2: マイグレーションを実行する**

```bash
bundle exec rails db:migrate
```

Expected: `== CreateCompanies: migrated` など3行

- [ ] **Step 2b: test DB にも適用する**

```bash
bundle exec rails db:migrate RAILS_ENV=test
```

Expected: `== CreateCompanies: migrated` など3行

- [ ] **Step 3: コミットする**

```bash
git add db/
git commit -m "feat: add companies, users, posts tables"
```

### Task 3: モデル定義

**Files:**
- Create: `app/models/company.rb`
- Create: `app/models/user.rb`
- Create: `app/models/post.rb`

- [ ] **Step 1: モデルファイルを作成する**

`app/models/company.rb`:
```ruby
class Company < ApplicationRecord
  has_many :users, dependent: :destroy
  has_many :posts, through: :users
end
```

`app/models/user.rb`:
```ruby
class User < ApplicationRecord
  belongs_to :company
  has_many :posts, dependent: :destroy
end
```

`app/models/post.rb`:
```ruby
class Post < ApplicationRecord
  belongs_to :user
  delegate :company, to: :user
end
```

- [ ] **Step 2: コミットする**

```bash
git add app/models/
git commit -m "feat: add company, user, post models"
```

---

## Chunk 3: RLS ポリシー定義

### Task 4: RLS 有効化マイグレーション

**Files:**
- Create: `db/migrate/*_enable_rls_policies.rb`

- [ ] **Step 1: マイグレーションを生成する**

```bash
bundle exec rails generate migration EnableRlsPolicies
```

- [ ] **Step 2: マイグレーションファイルを実装する**

生成されたファイルを以下の内容で上書きする：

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

- [ ] **Step 3: マイグレーションを実行する**

```bash
bundle exec rails db:migrate
```

Expected: `== EnableRlsPolicies: migrated`

> **重要:** PostgreSQL の superuser で接続している場合でも `FORCE ROW LEVEL SECURITY` により RLS が強制される。

- [ ] **Step 4: test DB にも適用する**

```bash
bundle exec rails db:migrate RAILS_ENV=test
```

- [ ] **Step 5: コミットする**

```bash
git add db/
git commit -m "feat: enable RLS policies for companies, users, posts"
```

---

## Chunk 4: RlsSessionService（コアロジック）

### Task 5: RlsSessionService の失敗テストを書く

**Files:**
- Create: `spec/services/rls_session_service_spec.rb`
- Create: `spec/factories/companies.rb`
- Create: `spec/factories/users.rb`
- Create: `spec/factories/posts.rb`
- Create: `spec/support/database_cleaner.rb`
- Modify: `spec/rails_helper.rb`

- [ ] **Step 1: FactoryBot のファクトリを作成する**

`spec/factories/companies.rb`:
```ruby
FactoryBot.define do
  factory :company do
    sequence(:name) { |n| "Company #{n}" }
  end
end
```

`spec/factories/users.rb`:
```ruby
FactoryBot.define do
  factory :user do
    sequence(:name) { |n| "User #{n}" }
    association :company
  end
end
```

`spec/factories/posts.rb`:
```ruby
FactoryBot.define do
  factory :post do
    sequence(:title) { |n| "Post #{n}" }
    body { "body text" }
    association :user
  end
end
```

- [ ] **Step 2: database_cleaner のサポートファイルを作成する**

`spec/support/database_cleaner.rb`:
```ruby
RSpec.configure do |config|
  config.before(:suite) do
    DatabaseCleaner.strategy = :transaction
    DatabaseCleaner.clean_with(:truncation)
  end

  config.around(:each) do |example|
    DatabaseCleaner.cleaning { example.run }
  end
end
```

- [ ] **Step 3: rails_helper.rb を修正する**

`spec/rails_helper.rb` に以下を追加（`RSpec.configure` ブロックの前）：

```ruby
Dir[Rails.root.join('spec/support/**/*.rb')].sort.each { |f| require f }
```

また `RSpec.configure` ブロック内に：

```ruby
config.include FactoryBot::Syntax::Methods
```

> **Note:** `spec/support/rls_helpers.rb` は本サンドボックスではスコープ外。`RlsSessionService.with_rls` をテスト内で直接呼ぶ方式を採用する。

- [ ] **Step 4: 失敗テストを書く**

`spec/services/rls_session_service_spec.rb`:
```ruby
require 'rails_helper'

RSpec.describe RlsSessionService do
  describe '.with_rls' do
    let(:company_a) { create(:company) }
    let(:company_b) { create(:company) }
    let(:user_a) { create(:user, company: company_a) }
    let(:user_b) { create(:user, company: company_b) }
    let!(:post_a) { create(:post, user: user_a) }
    let!(:post_b) { create(:post, user: user_b) }

    context 'company_a のコンテキストで実行する場合' do
      it 'company_a の posts のみ返る' do
        RlsSessionService.with_rls(user_id: user_a.id, company_id: company_a.id) do
          expect(Post.all.to_a).to eq [post_a]
        end
      end

      it 'company_b の post は含まれない' do
        RlsSessionService.with_rls(user_id: user_a.id, company_id: company_a.id) do
          expect(Post.all.to_a).not_to include(post_b)
        end
      end
    end

    context 'company_b のコンテキストで実行する場合' do
      it 'company_b の posts のみ返る' do
        RlsSessionService.with_rls(user_id: user_b.id, company_id: company_b.id) do
          expect(Post.all.to_a).to eq [post_b]
        end
      end
    end

    context 'JOINs の場合' do
      it 'posts JOIN users でも company_a のデータのみ返る' do
        RlsSessionService.with_rls(user_id: user_a.id, company_id: company_a.id) do
          results = Post.joins(:user).select('posts.title, users.name AS user_name')
          expect(results.length).to eq 1
          expect(results.first.title).to eq post_a.title
        end
      end
    end

    context 'バリデーション' do
      it 'user_id が nil の場合 ArgumentError を raise する' do
        expect {
          RlsSessionService.with_rls(user_id: nil, company_id: company_a.id) {}
        }.to raise_error(ArgumentError, 'user_id is required')
      end

      it 'company_id が nil の場合 ArgumentError を raise する' do
        expect {
          RlsSessionService.with_rls(user_id: user_a.id, company_id: nil) {}
        }.to raise_error(ArgumentError, 'company_id is required')
      end
    end
  end
end
```

- [ ] **Step 5: テストを実行して失敗を確認する**

```bash
bundle exec rspec spec/services/rls_session_service_spec.rb
```

Expected: `NameError: uninitialized constant RlsSessionService`（サービスがまだ存在しないため）

### Task 6: RlsSessionService を実装する

**Files:**
- Create: `app/services/rls_session_service.rb`

- [ ] **Step 1: services ディレクトリを作成してサービスを実装する**

```bash
mkdir -p app/services
```

`app/services/rls_session_service.rb`:
```ruby
class RlsSessionService
  def self.with_rls(user_id:, company_id:, &block)
    raise ArgumentError, 'user_id is required' if user_id.blank?
    raise ArgumentError, 'company_id is required' if company_id.blank?

    ApplicationRecord.transaction do
      conn = ApplicationRecord.connection
      conn.execute("SET LOCAL app.current_user_id = #{user_id.to_i}")
      conn.execute("SET LOCAL app.current_company_id = #{company_id.to_i}")
      block.call
    end
  end
end
```

- [ ] **Step 2: テストを実行して全パスを確認する**

```bash
bundle exec rspec spec/services/rls_session_service_spec.rb
```

Expected:
```
RlsSessionService
  .with_rls
    company_a のコンテキストで実行する場合
      company_a の posts のみ返る
      company_b の post は含まれない
    company_b のコンテキストで実行する場合
      company_b の posts のみ返る
    JOINs の場合
      posts JOIN users でも company_a のデータのみ返る
    バリデーション
      user_id が nil の場合 ArgumentError を raise する
      company_id が nil の場合 ArgumentError を raise する

6 examples, 0 failures
```

- [ ] **Step 3: コミットする**

```bash
git add app/services/ spec/
git commit -m "feat: add RlsSessionService with RSpec tests"
```

---

## Chunk 5: Controller & RlsConcern

### Task 7: RlsConcern と PostsController を実装する

**Files:**
- Create: `app/controllers/concerns/rls_concern.rb`
- Modify: `app/controllers/application_controller.rb`
- Create: `app/controllers/posts_controller.rb`
- Create: `config/routes.rb` (修正)

- [ ] **Step 1: RlsConcern を実装する**

`app/controllers/concerns/rls_concern.rb`:
```ruby
module RlsConcern
  extend ActiveSupport::Concern

  included do
    around_action :set_rls_context
  end

  private

  def set_rls_context
    # サンドボックス用: X-User-Id / X-Company-Id ヘッダーから取得
    user_id = request.headers['X-User-Id']
    company_id = request.headers['X-Company-Id']

    return yield if user_id.blank? || company_id.blank?

    RlsSessionService.with_rls(user_id: user_id, company_id: company_id) { yield }
  end
end
```

> **Note:** 本番では Devise 等の `current_user` から取得する。サンドボックスでは HTTP ヘッダーで代替。

- [ ] **Step 2: ApplicationController を修正する**

`app/controllers/application_controller.rb`:
```ruby
class ApplicationController < ActionController::Base
  include RlsConcern
end
```

- [ ] **Step 3: PostsController を作成する**

`app/controllers/posts_controller.rb`:
```ruby
class PostsController < ApplicationController
  def index
    @posts = Post.all
    render json: @posts.map { |p| { id: p.id, title: p.title, user_id: p.user_id } }
  end
end
```

- [ ] **Step 4: routes.rb にエンドポイントを追加する**

`config/routes.rb`:
```ruby
Rails.application.routes.draw do
  resources :posts, only: [:index]
end
```

- [ ] **Step 5: コミットする**

```bash
git add app/controllers/ config/routes.rb
git commit -m "feat: add RlsConcern and PostsController"
```

---

## Chunk 6: シードデータ & Rake タスク

### Task 8: シードデータを作成する

**Files:**
- Modify: `db/seeds.rb`

- [ ] **Step 1: seeds.rb を実装する**

`db/seeds.rb`:
```ruby
# テナント A
company_a = Company.create!(name: 'Company A')
user_a1 = User.create!(name: 'Alice', company: company_a)
user_a2 = User.create!(name: 'Bob', company: company_a)
Post.create!(title: 'Alice Post 1', body: 'Hello from Alice', user: user_a1)
Post.create!(title: 'Alice Post 2', body: 'Second post from Alice', user: user_a1)
Post.create!(title: 'Bob Post 1', body: 'Hello from Bob', user: user_a2)

# テナント B
company_b = Company.create!(name: 'Company B')
user_b1 = User.create!(name: 'Charlie', company: company_b)
Post.create!(title: 'Charlie Post 1', body: 'Hello from Charlie', user: user_b1)
Post.create!(title: 'Charlie Post 2', body: 'Second post from Charlie', user: user_b1)

puts "Seed complete:"
puts "  Company A: #{company_a.id}, users: #{company_a.users.pluck(:id)}"
puts "  Company B: #{company_b.id}, users: #{company_b.users.pluck(:id)}"
```

- [ ] **Step 2: シードを実行する**

```bash
bundle exec rails db:seed
```

Expected:
```
Seed complete:
  Company A: 1, users: [1, 2]
  Company B: 2, users: [3]
```

- [ ] **Step 3: コミットする**

```bash
git add db/seeds.rb
git commit -m "feat: add seed data for RLS verification"
```

### Task 9: Rake タスクを実装する

**Files:**
- Create: `lib/tasks/rls_verify.rake`

- [ ] **Step 1: Rake タスクを実装する**

`lib/tasks/rls_verify.rake`:
```ruby
namespace :rls do
  desc "RLS 基本動作確認: テナント分離"
  task verify_isolation: :environment do
    puts "\n=== Company A のコンテキスト ==="
    RlsSessionService.with_rls(user_id: 1, company_id: 1) do
      puts "Companies visible: #{Company.pluck(:name).inspect}"
      puts "Users visible:     #{User.pluck(:name).inspect}"
      puts "Posts visible:     #{Post.pluck(:title).inspect}"
    end

    puts "\n=== Company B のコンテキスト ==="
    RlsSessionService.with_rls(user_id: 3, company_id: 2) do
      puts "Companies visible: #{Company.pluck(:name).inspect}"
      puts "Users visible:     #{User.pluck(:name).inspect}"
      puts "Posts visible:     #{Post.pluck(:title).inspect}"
    end
  end

  desc "RLS JOINs 検証: posts JOIN users"
  task verify_joins: :environment do
    puts "\n=== JOINs 検証 (Company A コンテキスト) ==="
    RlsSessionService.with_rls(user_id: 1, company_id: 1) do
      results = Post.joins(:user).select('posts.title, users.name AS user_name')
      results.each do |r|
        puts "  Post: '#{r.title}' by '#{r.user_name}'"
      end
      puts "Total: #{results.length} posts"
    end

    puts "\n=== JOINs 検証 (Company B コンテキスト) ==="
    RlsSessionService.with_rls(user_id: 3, company_id: 2) do
      results = Post.joins(:user).select('posts.title, users.name AS user_name')
      results.each do |r|
        puts "  Post: '#{r.title}' by '#{r.user_name}'"
      end
      puts "Total: #{results.length} posts"
    end
  end

  desc "RLS バイパス確認: コンテキストなしで全件 0 件"
  task verify_bypass: :environment do
    puts "\n=== RLS コンテキストなし ==="
    puts "Companies: #{Company.count}"
    puts "Users:     #{User.count}"
    puts "Posts:     #{Post.count}"
    puts "(すべて 0 件であれば RLS が正常に機能している)"
  end

  desc "全シナリオを順番に実行する"
  task verify_all: [:verify_bypass, :verify_isolation, :verify_joins] do
    puts "\n=== 全シナリオ完了 ==="
  end
end
```

- [ ] **Step 2: Rake タスクを実行して動作確認する**

まずバイパス確認（コンテキストなし → 0件）：

```bash
bundle exec rake rls:verify_bypass
```

Expected:
```
=== RLS コンテキストなし ===
Companies: 0
Users:     0
Posts:     0
(すべて 0 件であれば RLS が正常に機能している)
```

テナント分離確認：

```bash
bundle exec rake rls:verify_isolation
```

Expected:
```
=== Company A のコンテキスト ===
Companies visible: ["Company A"]
Users visible:     ["Alice", "Bob"]
Posts visible:     ["Alice Post 1", "Alice Post 2", "Bob Post 1"]

=== Company B のコンテキスト ===
Companies visible: ["Company B"]
Users visible:     ["Charlie"]
Posts visible:     ["Charlie Post 1", "Charlie Post 2"]
```

JOINs 確認：

```bash
bundle exec rake rls:verify_joins
```

Expected:
```
=== JOINs 検証 (Company A コンテキスト) ===
  Post: 'Alice Post 1' by 'Alice'
  Post: 'Alice Post 2' by 'Alice'
  Post: 'Bob Post 1' by 'Bob'
Total: 3 posts

=== JOINs 検証 (Company B コンテキスト) ===
  Post: 'Charlie Post 1' by 'Charlie'
  Post: 'Charlie Post 2' by 'Charlie'
Total: 2 posts
```

- [ ] **Step 3: コミットする**

```bash
git add lib/tasks/
git commit -m "feat: add RLS verification rake tasks"
```

---

## Chunk 7: 全体確認

### Task 10: 全テストを実行する

- [ ] **Step 1: 全 RSpec テストを実行する**

```bash
bundle exec rspec
```

Expected: `X examples, 0 failures`

- [ ] **Step 2: 全 Rake シナリオを一括実行する**

```bash
bundle exec rake rls:verify_all
```

- [ ] **Step 3: 最終コミットする**

```bash
git add .
git commit -m "chore: verify all RLS scenarios pass"
```

---

## 検証チェックリスト

| 検証項目 | 確認コマンド | 期待結果 |
|---|---|---|
| RLS コンテキストなしで 0 件 | `rake rls:verify_bypass` | すべて 0 件 |
| テナント A から B のデータが見えない | `rake rls:verify_isolation` | A は A のデータのみ |
| JOINs でも分離が効く | `rake rls:verify_joins` | テナントをまたがない |
| RSpec 全パス | `rspec` | 0 failures |

---

## トラブルシューティング

**`SET LOCAL` が効かない（全件返ってくる）**
→ トランザクションの外で実行されている。`RlsSessionService.with_rls` のブロック内であることを確認。

**`current_setting` で `uninitialized parameter` エラー**
→ `current_setting('...', true)` の第 2 引数が `true`（missing_ok）になっているか確認。

**シードデータが 0 件に見える**
→ `verify_bypass` タスクで確認。RLS が正常に機能している証拠。`psql` で直接 `SELECT * FROM posts` すると全件見える。

**Rake タスクで `ActiveRecord::RecordNotFound` またはデータが空になる**
→ Rake タスクのハードコードされた ID（`user_id: 1, company_id: 1` 等）はシードを 1 度だけ実行した場合の連番 ID を前提とする。`db:reset` 後に再シードした場合は ID がリセットされるが、`db:seed` を複数回実行すると ID がずれる。必ず `bundle exec rails db:reset db:seed` で環境をリセットしてから Rake タスクを実行すること。

**test DB の RLS ポリシーが未適用**
→ `rails db:migrate RAILS_ENV=test` を再実行する。
