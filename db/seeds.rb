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
