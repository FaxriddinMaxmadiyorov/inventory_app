# Sends a site user to the CRM: an Account with a linked Contact in Salesforce.
class SalesforceProfilesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_user
  before_action :require_settings
  before_action :require_not_sent

  def new
    @profile = SalesforceProfile.for(@user)
  end

  def create
    @profile = SalesforceProfile.new(profile_params)
    return render(:new, status: :unprocessable_entity) unless @profile.valid?

    # The row lock makes a second click wait for the first request, so one user
    # never gets two Accounts.
    @user.with_lock do
      next if @user.salesforce_account_id.present?

      ids = Salesforce::Client.new.create_account_with_contact(
        account: @profile.account_attributes, contact: @profile.contact_attributes(@user)
      )
      @user.update!(salesforce_account_id: ids[:account_id], salesforce_contact_id: ids[:contact_id])
    end

    redirect_to user_path(@user), notice: t("salesforce.sent")
  rescue Salesforce::Error => e
    logger.warn("Salesforce: #{e.message}")
    flash.now[:alert] = t("salesforce.failed", message: e.message)
    render :new, status: :bad_gateway
  end

  private

  # Only the user and admins.
  def set_user
    @user = User.find(params[:user_id])
    forbidden! unless current_user.id == @user.id || current_user.admin?
  end

  def require_settings
    redirect_to user_path(@user), alert: t("salesforce.not_configured") unless Salesforce::Client.configured?
  end

  def require_not_sent
    redirect_to user_path(@user), notice: t("salesforce.already_sent") if @user.salesforce_account_id.present?
  end

  def profile_params
    params.fetch(:salesforce_profile, {}).permit(:company, :website, :phone, :first_name, :last_name, :title)
  end
end
