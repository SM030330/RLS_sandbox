class RlsSessionService
  def self.with_rls(user_id:, company_id:, &block)
    raise ArgumentError, 'user_id is required' if user_id.blank?
    raise ArgumentError, 'company_id is required' if company_id.blank?

    ApplicationRecord.transaction do
      conn = ApplicationRecord.connection
      conn.execute("SET LOCAL ROLE rls_app")
      conn.execute("SET LOCAL app.current_user_id = #{user_id.to_i}")
      conn.execute("SET LOCAL app.current_company_id = #{company_id.to_i}")
      block.call
    end
  end
end
