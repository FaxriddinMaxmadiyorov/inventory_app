class AddApiTokenToInventories < ActiveRecord::Migration[8.0]
  # Key of the read-only API: one token per inventory, empty until the owner asks for it.
  def change
    add_column :inventories, :api_token, :string
    add_index :inventories, :api_token, unique: true
  end
end
