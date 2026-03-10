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
