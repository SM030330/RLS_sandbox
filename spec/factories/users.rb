FactoryBot.define do
  factory :user do
    sequence(:name) { |n| "User #{n}" }
    association :company
  end
end
