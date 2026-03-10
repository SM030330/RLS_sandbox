class Post < ApplicationRecord
  belongs_to :user
  delegate :company, to: :user
end
