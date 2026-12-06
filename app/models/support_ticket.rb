# A support request written by a user. Not stored in the database: it is turned
# into a JSON file and uploaded to Dropbox, where a Power Automate flow picks it
# up and notifies the admins.
class SupportTicket
  include ActiveModel::Model
  include ActiveModel::Attributes

  PRIORITIES = %w[High Average Low].freeze

  attribute :summary, :string
  attribute :priority, :string, default: "Average"
  attribute :link, :string
  attribute :inventory_id, :integer

  attr_accessor :user

  validates :summary, presence: true, length: { maximum: 2000 }
  validates :priority, inclusion: { in: PRIORITIES }

  def inventory
    @inventory ||= Inventory.find_by(id: inventory_id) if inventory_id
  end

  # The content of the uploaded file. The keys are the titles the flow shows in its e-mail.
  def as_json(*)
    {
      "Reported by" => "#{user.name} <#{user.email}>",
      "Inventory" => inventory&.title,
      "Link" => link,
      "Priority" => priority,
      "Summary" => summary.to_s.strip,
      "Admins" => User.where(admin: true, blocked: false).order(:id).pluck(:email),
      "Created at" => Time.current.utc.iso8601
    }
  end

  def file_name
    "ticket-#{Time.current.utc.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(3)}.json"
  end

  # Sends the ticket to Dropbox and returns the path of the stored file.
  def upload
    folder = ENV["DROPBOX_FOLDER"].to_s.strip.chomp("/")
    Dropbox::Client.new.upload(path: "#{folder}/#{file_name}", content: JSON.pretty_generate(as_json))
  end
end
