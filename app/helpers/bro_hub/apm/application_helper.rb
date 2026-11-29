module BroHub::Apm
  module ApplicationHelper
    # The apm feature's additions to BroHub's styles, once per page (and nonce-friendly).
    def apm_styles
      content_for(:head, render("bro_hub/apm/shared/page_styles")) unless content_for?(:head)
      nil
    end

    def apm_int(value)
      value.nil? ? "-" : number_with_delimiter(value)
    end

    def apm_ms(value)
      return "-" if value.nil?

      value = value.to_f
      value >= 1000 ? "#{(value / 1000).round(2)} s" : "#{value.round(value < 10 ? 2 : 1)} ms"
    end

    def apm_pct(value)
      value.nil? ? "-" : "#{value}%"
    end

    # ISO8601 string from the API, or a Time/epoch from the gem's own state -> "5 minutes ago", exact time on hover.
    def apm_time(value)
      time = case value
      when nil, "" then nil
      when Time, ActiveSupport::TimeWithZone then value
      when Numeric then Time.at(value)
      else parse_api_time(value)
      end
      return content_tag(:span, "-", class: "bh-cell-muted") unless time

      content_tag(:span, "#{time_ago_in_words(time)} ago", title: time.utc.iso8601)
    end

    # A malformed value from the API shows as "-" instead of taking the page down.
    def parse_api_time(value)
      Time.zone.parse(value.to_s)
    rescue ArgumentError, RangeError
      nil
    end

    def apm_error_rate_tone(rate)
      rate = rate.to_f
      rate >= 5 ? :red : (rate >= 1 ? :amber : :green)
    end

    def apm_tag(text, style = nil)
      content_tag(:span, text, class: [ "bh-tag", style ].compact_blank)
    end

    # What went wrong reaching DeadBro, in words that say what to do about it.
    def apm_error_notice(error)
      advice = case error.kind
      when :not_configured then "Configure the dead_bro gem with this app's API key."
      when :unauthorized then "Check the API key in the dead_bro configuration: DeadBro does not recognise it."
      when :unavailable then "DeadBro could not read its data just now. Try again in a minute."
      when :network then "This server could not reach DeadBro. Check the network and the apm base_url."
      else "Try again in a minute."
      end
      content_tag(:div, class: "bh-alert bh-alert-error") { safe_join([ content_tag(:strong, error.message), " ", advice ]) }
    end

    # Tiny bar chart: values -> inline SVG, one bar per value, scaled to the largest.
    def apm_bars(values, tone: "var(--bh-violet)", width: 420, height: 56)
      values = Array(values).map(&:to_f)
      return content_tag(:div, "No data in this window", class: "bh-cell-muted") if values.empty? || values.max <= 0

      gap = 2
      bar = [ (width - gap * (values.size - 1)).fdiv(values.size), 1 ].max
      rects = values.each_with_index.map do |value, i|
        h = [ value / values.max * height, 1 ].max
        tag.rect(x: (i * (bar + gap)).round(2), y: (height - h).round(2), width: bar.round(2), height: h.round(2), fill: tone)
      end
      tag.svg(safe_join(rects), viewBox: "0 0 #{width} #{height}", width: "100%", height: height, preserveAspectRatio: "none",
        role: "img", class: "dbh-bars")
    end

    # A row of chips linking to the same page with one param changed.
    def apm_chips(param, options, current, label_for: nil)
      links = options.map do |option|
        link_to((label_for ? label_for.call(option) : option), url_for(request.query_parameters.symbolize_keys.merge(param => option, offset: nil)),
          class: [ "bh-chip", ("is-on" if option.to_s == current.to_s) ])
      end
      safe_join(links, " ")
    end

    def apm_pager(rows_shown, per_page, offset)
      links = []
      links << link_to("← Newer", url_for(request.query_parameters.symbolize_keys.merge(offset: [ offset - per_page, 0 ].max)), class: "bh-link-quiet") if offset.positive?
      links << link_to("Older →", url_for(request.query_parameters.symbolize_keys.merge(offset: offset + per_page)), class: "bh-link-quiet") if rows_shown >= per_page
      return if links.empty?

      content_tag(:div, class: "bh-pager") { safe_join([ content_tag(:span, "#{offset + 1}-#{offset + rows_shown}", class: "bh-meta"), *links ]) }
    end

    def apm_yes_no(value, yes: "on", no: "off")
      return apm_tag("unknown") if value.nil?

      value ? apm_tag(yes, "is-green") : apm_tag(no, "is-amber")
    end
  end
end
