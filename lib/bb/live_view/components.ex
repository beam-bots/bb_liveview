# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components do
  @moduledoc """
  The function components dashboard panels are built from.

  `use BB.LiveView.Panel` imports them. Each draws with the dashboard's own
  `bb-` classes, so it follows the light and dark themes.
  [Panel Components](panel-components.html) shows how they fit together,
  and the classes and colours to use beside them.
  """

  use Phoenix.Component

  @doc """
  The frame every dashboard panel is drawn in: a title, optional actions,
  and a body of cells.

  Given a `message`, the cells are handed its payload, and the panel says
  it is waiting until the first message arrives, so the cells never see
  `nil`. Leave `message` out for a panel that isn't showing one.

  ## Examples

      <.panel title="Battery" message={@message}>
        <:action><.button phx-click="reset">Reset</.button></:action>
        <:cell :let={battery}>{battery.voltage}</:cell>
        <:cell :let={battery} label="Status">{battery.power_supply_status}</:cell>
      </.panel>

      <.panel title="Weather">
        <p>Fine, mostly.</p>
      </.panel>
  """
  attr(:title, :string, required: true, doc: "The panel's heading: usually `@title`.")

  attr(:message, :any,
    doc: "A `BB.Message` or `nil`. Its payload is handed to the cells and the inner block."
  )

  attr(:waiting, :string,
    default: "Waiting for the first message…",
    doc: "Shown while `message` is `nil`."
  )

  attr(:class, :any, default: nil, doc: "Added to the frame's classes.")
  attr(:rest, :global, doc: "Other attributes, such as `data-` ones, for the frame.")

  slot(:action, doc: "Controls in the header.")
  slot(:inner_block, doc: "The body, above any cells.")

  slot :cell, doc: "A cell of the body. Cells sit side by side and wrap." do
    attr(:label, :string, doc: "A heading for the cell.")
    attr(:class, :any, doc: "Added to the cell's classes.")
  end

  def panel(assigns) do
    ~H"""
    <div class={["bb-panel-frame", @class]} {@rest}>
      <div class="bb-panel-header">
        <h2 class="bb-panel-title">{@title}</h2>
        <div :if={@action != []} class="bb-panel-actions">
          {render_slot(@action)}
        </div>
      </div>

      <div class="bb-panel-body">
        <p :if={waiting?(assigns)} class="bb-empty-state-message" data-role="panel-waiting">
          {@waiting}
        </p>

        <%= if not waiting?(assigns) do %>
          {render_slot(@inner_block, payload(assigns))}

          <div :if={@cell != []} class="bb-panel-cells">
            <div :for={cell <- @cell} class={["bb-panel-cell", cell[:class]]} data-role="panel-cell">
              <h3 :if={cell[:label]} class="bb-panel-cell-label">{cell.label}</h3>
              {render_slot(cell, payload(assigns))}
            </div>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  defp waiting?(assigns), do: Map.has_key?(assigns, :message) and is_nil(assigns.message)

  defp payload(%{message: %BB.Message{payload: payload}}), do: payload
  defp payload(_assigns), do: nil

  @doc """
  A reading as a large number with its unit beside it, in the dashboard's
  locale. `nil` shows as a dash.

  ## Examples

      <.value value={Localize.Unit.new!(12.42, "volt")} />
      <.value value={0.72} unit="%" fractional_digits={0} />
  """
  attr(:value, :any, required: true, doc: "A `Localize.Unit`, a number, or `nil`.")
  attr(:unit, :string, default: nil, doc: "The unit to show after a plain number.")
  attr(:fractional_digits, :integer, default: 1, doc: "Digits after the decimal point.")

  attr(:format, :atom,
    default: :narrow,
    values: [:long, :short, :narrow],
    doc: "How a `Localize.Unit`'s unit is written."
  )

  attr(:class, :any,
    default: nil,
    doc: "Added to the value's classes: `bb-value-small` for a smaller number."
  )

  def value(assigns) do
    assigns = assign(assigns, :parts, value_parts(assigns))

    ~H"""
    <span class={["bb-value", @class]} data-role="value">
      <span class="bb-value-number">{@parts.number}</span>
      <span :if={@parts.unit != ""} class="bb-value-unit">{@parts.unit}</span>
    </span>
    """
  end

  defp value_parts(%{value: nil}), do: %{number: "—", unit: ""}

  defp value_parts(%{value: %Localize.Unit{} = unit} = assigns) do
    options = [format: assigns.format, fractional_digits: assigns.fractional_digits]
    unit = %{unit | value: shown_number(unit.value, assigns.fractional_digits)}

    case Localize.Unit.to_parts(unit, options) do
      {:ok, parts} ->
        {unit_parts, number_parts} = Enum.split_with(parts, &(&1.type == :unit))

        %{
          number: number_parts |> Enum.map_join(& &1.value) |> String.trim(),
          unit: Enum.map_join(unit_parts, & &1.value)
        }

      {:error, _no_direct_pattern} ->
        compound_value_parts(unit, options)
    end
  end

  defp value_parts(%{value: number} = assigns) when is_number(number) do
    {:ok, formatted} =
      number
      |> shown_number(assigns.fractional_digits)
      |> Localize.Number.to_string(fractional_digits: assigns.fractional_digits)

    %{number: formatted, unit: assigns.unit || ""}
  end

  # Rounded as it will be shown, so that a reading a hair below zero shows as
  # zero rather than "-0.00".
  defp shown_number(number, fractional_digits) when is_float(number) do
    case Float.round(number, fractional_digits) do
      rounded when rounded == 0 -> 0.0
      rounded -> rounded
    end
  end

  defp shown_number(number, _fractional_digits), do: number

  # A compound unit, such as metres per second squared, has no pattern of its
  # own to split, so the number is found at the start of the whole.
  defp compound_value_parts(unit, options) do
    {:ok, whole} = Localize.Unit.to_string(unit, options)

    {:ok, number} =
      Localize.Number.to_string(unit.value, fractional_digits: options[:fractional_digits])

    case String.split_at(whole, String.length(number)) do
      {^number, unit_text} -> %{number: number, unit: String.trim(unit_text)}
      _elsewhere -> %{number: whole, unit: ""}
    end
  end

  @doc """
  A line of a reading's recent history, drawn in the browser.

  The browser keeps the history: each time the server renders a new
  `sample`, the `Sparkline` hook adds `value` to it and forgets anything
  older than `window` seconds. So a sparkline starts with only the current
  reading when the page loads. Give each message its own `sample`, such as its `monotonic_time`,
  so that a reading that holds steady is still drawn.

  Without `min` and `max` the line is scaled to what the window holds.

  ## Examples

      <.sparkline id={"\#{@id}-voltage"} value={battery.voltage} sample={@message.monotonic_time} />
  """
  attr(:id, :string,
    required: true,
    doc: "Unique on the page, such as `\"\#{@id}-voltage\"`."
  )

  attr(:value, :any, required: true, doc: "A number, or `nil` for no reading.")
  attr(:sample, :any, required: true, doc: "What makes this reading a new one.")
  attr(:window, :integer, default: 60, doc: "How many seconds of history to show.")
  attr(:min, :any, default: nil, doc: "The value at the bottom. Lower readings are drawn there.")
  attr(:max, :any, default: nil, doc: "The value at the top. Higher readings are drawn there.")
  attr(:class, :any, default: nil, doc: "Added to the sparkline's classes.")

  def sparkline(assigns) do
    ~H"""
    <div
      id={@id}
      class={["bb-sparkline", @class]}
      phx-hook="Sparkline"
      phx-update="ignore"
      data-role="sparkline"
      data-value={@value}
      data-sample={@sample}
      data-window={@window}
      data-min={@min}
      data-max={@max}
    >
    </div>
    """
  end

  @doc """
  A spinning circle, for something under way.

  ## Examples

      <.spinner :if={@saving?} />
  """
  def spinner(assigns) do
    ~H"""
    <div class="bb-spinner" role="status" aria-label="Loading">
      <svg class="bb-spinner-icon" viewBox="0 0 24 24" fill="none">
        <circle
          class="bb-spinner-track"
          cx="12"
          cy="12"
          r="10"
          stroke="currentColor"
          stroke-width="3"
        />
        <path
          class="bb-spinner-head"
          d="M12 2a10 10 0 0 1 10 10"
          stroke="currentColor"
          stroke-width="3"
          stroke-linecap="round"
        />
      </svg>
    </div>
    """
  end

  @doc """
  A short status, in capitals: outlined by default, or filled with the
  dashboard's colour for `success`, `warning` or `danger`.

  ## Examples

      <.badge variant="success">Armed</.badge>
      <.badge variant="danger">Error</.badge>
  """
  attr(:variant, :string,
    default: "muted",
    values: ~w(success warning danger muted),
    doc: "`muted` is outlined; the others are filled with the dashboard's colour for it."
  )

  slot(:inner_block, required: true, doc: "The status.")

  def badge(assigns) do
    ~H"""
    <span class={"bb-badge bb-badge-#{@variant}"}>
      {render_slot(@inner_block)}
    </span>
    """
  end

  @doc """
  A button, `outline` unless given another variant.

  ## Examples

      <.button phx-click="reset" phx-target={@myself}>Reset</.button>
      <.button variant="primary" type="submit" disabled={@saving?}>Save</.button>
  """
  attr(:type, :string, default: "button", doc: "`submit` for a form's button.")

  attr(:variant, :string,
    default: "outline",
    values: ~w(primary warning danger outline),
    doc: "`primary` for the main action, `warning` and `danger` for ones to think twice about."
  )

  attr(:disabled, :boolean, default: false)

  attr(:class, :string,
    default: nil,
    doc: "Added to the button's classes: `bb-button-small` for a smaller one."
  )

  attr(:rest, :global, doc: "Other attributes, such as `phx-click` and `phx-target`.")
  slot(:inner_block, required: true, doc: "The button's label.")

  def button(assigns) do
    ~H"""
    <button
      type={@type}
      class={["bb-button", "bb-button-#{@variant}", @class]}
      disabled={@disabled}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc """
  A quiet, centred message, for a panel with nothing to show yet.

  ## Examples

      <.empty_state message="No events yet" />
  """
  attr(:message, :string, required: true)

  def empty_state(assigns) do
    ~H"""
    <div class="bb-empty-state">
      <p class="bb-empty-state-message">{@message}</p>
    </div>
    """
  end

  @doc """
  A message outlined in the dashboard's colour for danger, for something
  that went wrong.

  ## Examples

      <.error_message message="Failed to load robot data" />
  """
  attr(:message, :string, required: true)

  def error_message(assigns) do
    ~H"""
    <div class="bb-error-message" role="alert">
      <span class="bb-error-icon">!</span>
      <span>{@message}</span>
    </div>
    """
  end
end
