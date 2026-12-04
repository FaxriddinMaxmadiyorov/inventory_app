class AddSalesforceIdsToUsers < ActiveRecord::Migration[8.0]
  # IDs of the Account and the Contact created in Salesforce for this user.
  # While they are empty the user has not been sent to the CRM yet.
  def change
    add_column :users, :salesforce_account_id, :string
    add_column :users, :salesforce_contact_id, :string
  end
end
