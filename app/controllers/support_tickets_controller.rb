# "Create support ticket": asks for a summary and a priority and uploads the
# ticket as a JSON file to Dropbox.
class SupportTicketsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_settings

  def new
    @ticket = SupportTicket.new(link: own_link(params[:link] || request.referer), inventory_id: params[:inventory_id])
  end

  def create
    @ticket = SupportTicket.new(ticket_params)
    @ticket.link = own_link(@ticket.link)
    @ticket.user = current_user
    return render(:new, status: :unprocessable_entity) unless @ticket.valid?

    @ticket.upload
    redirect_to @ticket.link, notice: t("support.sent")
  rescue Dropbox::Error => e
    logger.warn("Dropbox: #{e.message}")
    flash.now[:alert] = t("support.failed", message: e.message)
    render :new, status: :bad_gateway
  end

  private

  def require_settings
    redirect_to root_path, alert: t("support.not_configured") unless Dropbox::Client.configured?
  end

  # The page the ticket is about. Only pages of this site are accepted: the value
  # comes from the browser, ends up in the e-mail to the admins and is used for the
  # redirect after sending.
  def own_link(value)
    value.to_s.start_with?("#{request.base_url}/") ? value.to_s : root_url
  end

  def ticket_params
    params.fetch(:support_ticket, {}).permit(:summary, :priority, :link, :inventory_id)
  end
end
