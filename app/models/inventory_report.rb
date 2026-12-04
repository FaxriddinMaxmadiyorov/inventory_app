# What the external API returns about one inventory: its fields with aggregated
# values. Items themselves are never included.
class InventoryReport
  POPULAR_KINDS = %w[string select].freeze

  def initialize(inventory)
    @inventory = inventory
    @stats = InventoryStats.new(inventory)
  end

  def as_json(*)
    {
      id: @inventory.id,
      title: @inventory.title,
      description: @inventory.description,
      category: @inventory.category&.name,
      items_count: @stats.items_count,
      updated_at: @inventory.updated_at.iso8601,
      fields: @inventory.custom_fields.map { |field| field_json(field) }
    }
  end

  private

  def field_json(field)
    { title: field.name, type: field.kind, description: field.description }.merge(aggregates(field))
  end

  # number: filled, average, min, max      string, select: popular values
  # bool: how many are checked             text, link: how many are filled
  def aggregates(field)
    case field.kind
    when "number"
      row = @stats.numbers.find { |entry| entry.field.column == field.column }
      { filled: row.count, average: number(row.average), min: number(row.min), max: number(row.max) }
    when "bool"
      { checked: @stats.flags.find { |entry| entry.field.column == field.column }.checked }
    when *POPULAR_KINDS
      values = @stats.popular.find { |entry| entry.field.column == field.column }.values
      { popular: values.map { |value, count| { value: value, count: count } } }
    else
      { filled: @stats.filled[field.column] }
    end
  end

  # JSON numbers instead of the strings BigDecimal turns into.
  def number(value)
    value&.to_f&.round(4)
  end
end
