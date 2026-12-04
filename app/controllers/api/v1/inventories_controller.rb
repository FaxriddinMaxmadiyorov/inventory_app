module Api
  module V1
    # Read-only API for external applications (for example the Odoo module).
    #
    #   GET /api/v1/inventory
    #   Authorization: Bearer <api token of an inventory>
    #
    # ActionController::API has no session, cookies or CSRF check: the caller is
    # identified by the token only.
    class InventoriesController < ActionController::API
      def show
        token = request.authorization.to_s[/\ABearer\s+(\S+)\z/i, 1]
        inventory = Inventory.find_by(api_token: token) if token.present?

        if inventory
          render json: InventoryReport.new(inventory)
        else
          response.headers["WWW-Authenticate"] = "Bearer"
          render json: { error: "Invalid or missing API token" }, status: :unauthorized
        end
      end
    end
  end
end
