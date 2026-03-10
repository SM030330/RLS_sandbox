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
