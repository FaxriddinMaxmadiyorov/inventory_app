# The form shown before a user is sent to Salesforce. Not stored in the database:
# it only checks the input and turns it into fields of the Salesforce objects.
class SalesforceProfile
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :company, :string
  attribute :website, :string
  attribute :phone, :string
  attribute :first_name, :string
  attribute :last_name, :string
  attribute :title, :string

  # Name and LastName are required by Salesforce; the limits are the sizes of its fields.
  validates :company, presence: true, length: { maximum: 255 }
  validates :last_name, presence: true, length: { maximum: 80 }
  validates :first_name, length: { maximum: 40 }
  validates :title, length: { maximum: 128 }
  validates :phone, length: { maximum: 40 }
  validates :website, length: { maximum: 255 }

  # A new form with the name of the user split into first and last name.
  def self.for(user)
    words = user.name.to_s.split
    new(last_name: words.pop, first_name: words.join(" "))
  end

  def account_attributes
    { Name: company, Website: website, Phone: phone }.transform_values { |value| value.to_s.strip }.reject { |_, value| value.empty? }
  end

  # The e-mail is taken from the site account and cannot be typed in the form.
  def contact_attributes(user)
    { FirstName: first_name, LastName: last_name, Title: title, Phone: phone, Email: user.email }
      .transform_values { |value| value.to_s.strip }.reject { |_, value| value.empty? }
  end
end
