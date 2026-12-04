require "test_helper"

class ApiTest < ActionDispatch::IntegrationTest
  setup do
    @owner = create_user("Owner")
    @inventory = create_inventory(@owner, description: "Office laptops", category: Category.create!(name: "Equipment"))
    @inventory.apply_fields([{ kind: "string", slot: 1, name: "Model", description: "Vendor name" }, { kind: "number", slot: 2, name: "Price" },
                             { kind: "bool", slot: 1, name: "In use" }, { kind: "select", slot: 1, name: "Type", options: "A\nB" },
                             { kind: "text", slot: 1, name: "Notes" }])
    @inventory.save!
    @inventory.regenerate_api_token
    [["Thinkpad", 900, true, "A", "ok"], ["Thinkpad", 1100.5, false, "B", nil], ["Latitude", nil, true, "A", nil]].each do |model, price, used, type, notes|
      @inventory.items.create!(custom_string1: model, custom_number2: price, custom_bool1: used, custom_select1: type, custom_text1: notes, user: @owner)
    end
  end

  def api(token)
    get api_v1_inventory_path, headers: (token ? { "Authorization" => "Bearer #{token}" } : {})
  end

  test "returns the inventory with aggregated values of every field" do
    api @inventory.api_token
    assert_response :success
    assert_equal "application/json", response.media_type

    data = response.parsed_body
    assert_equal [@inventory.id, "Laptops", "Office laptops", "Equipment", 3],
                 data.values_at("id", "title", "description", "category", "items_count")
    assert_equal %w[Model Price In\ use Type Notes], data["fields"].map { |field| field["title"] }, "fields keep their order"

    model, price, used, type, notes = data["fields"]
    assert_equal({ "title" => "Model", "type" => "string", "description" => "Vendor name",
                   "popular" => [{ "value" => "Thinkpad", "count" => 2 }, { "value" => "Latitude", "count" => 1 }] }, model)
    assert_equal({ "title" => "Price", "type" => "number", "description" => nil, "filled" => 2, "average" => 1000.25, "min" => 900.0, "max" => 1100.5 }, price)
    assert_equal({ "title" => "In use", "type" => "bool", "description" => nil, "checked" => 2 }, used)
    assert_equal [{ "value" => "A", "count" => 2 }, { "value" => "B", "count" => 1 }], type["popular"]
    assert_equal({ "title" => "Notes", "type" => "text", "description" => nil, "filled" => 1 }, notes)
  end

  test "items are never part of the answer" do
    api @inventory.api_token
    assert_no_match(/custom_id|custom_string1/, response.body)
    assert_not_includes response.parsed_body.keys, "items"
    assert_not_includes response.parsed_body.keys, "api_token"
  end

  test "an empty inventory answers with empty aggregates" do
    empty = create_inventory(@owner, title: "Empty")
    empty.apply_fields([{ kind: "number", slot: 1, name: "Weight" }, { kind: "string", slot: 1, name: "Name" }])
    empty.save!
    empty.regenerate_api_token
    api empty.api_token
    assert_equal [{ "title" => "Weight", "type" => "number", "description" => nil, "filled" => 0, "average" => nil, "min" => nil, "max" => nil },
                  { "title" => "Name", "type" => "string", "description" => nil, "popular" => [] }], response.parsed_body["fields"]

    plain = create_inventory(@owner, title: "No fields")
    plain.regenerate_api_token
    api plain.api_token
    assert_equal [], response.parsed_body["fields"]
  end

  test "a token opens only its own inventory" do
    other = create_inventory(@owner, title: "Books")
    other.regenerate_api_token
    api other.api_token
    assert_equal "Books", response.parsed_body["title"]
    assert_equal [], response.parsed_body["fields"]
  end

  test "a missing, wrong or replaced token is rejected" do
    old = @inventory.api_token
    create_inventory(@owner, title: "Without token") # its api_token is NULL and must not match an empty header
    @inventory.regenerate_api_token

    [nil, "", "wrong", old].each do |token|
      api token
      assert_response :unauthorized, token.inspect
      assert_equal({ "error" => "Invalid or missing API token" }, response.parsed_body)
      assert_equal "Bearer", response.headers["WWW-Authenticate"]
    end

    get api_v1_inventory_path, headers: { "Authorization" => "Basic #{@inventory.api_token}" }
    assert_response :unauthorized
    get api_v1_inventory_path, params: { token: @inventory.api_token }
    assert_response :unauthorized, "the token is accepted only in the header"
  end

  test "works without a session or a CSRF token and for a private inventory" do
    @inventory.update!(is_public: false)
    api @inventory.api_token
    assert_response :success
    assert_nil response.headers["Set-Cookie"]
  end

  test "the statistics tab still renders" do
    get inventory_path(@inventory, tab: "stats")
    assert_response :success
    assert_select "td", "Price"
  end
end
