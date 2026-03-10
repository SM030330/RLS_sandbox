class PostsController < ApplicationController
  def index
    @posts = Post.all
    render json: @posts.map { |p| { id: p.id, title: p.title, user_id: p.user_id } }
  end
end
