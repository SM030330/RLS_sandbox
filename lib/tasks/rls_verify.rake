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
    puts "\n=== RLS コンテキストなし (rls_app ロールで接続) ==="
    # rls_app ロールに切り替えてコンテキストなしでクエリ
    # SET ROLE (not LOCAL) to persist across the block for demonstration
    ApplicationRecord.transaction do
      conn = ApplicationRecord.connection
      conn.execute("SET LOCAL ROLE rls_app")
      puts "Companies: #{Company.count}"
      puts "Users:     #{User.count}"
      puts "Posts:     #{Post.count}"
      puts "(すべて 0 件であれば RLS が正常に機能している)"
    end
  end

  desc "全シナリオを順番に実行する"
  task verify_all: [ :verify_bypass, :verify_isolation, :verify_joins ] do
    puts "\n=== 全シナリオ完了 ==="
  end
end
