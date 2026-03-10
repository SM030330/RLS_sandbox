FactoryBot.define do
  factory :post do
    sequence(:title) { |n| "Post #{n}" }
    body { "body text" }
    association :user
  end
end
