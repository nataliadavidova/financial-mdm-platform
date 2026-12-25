{% macro safe_parse_timestamp(expression, format_hint) -%}
case
    when {{ blank_to_null(expression) }} is null then null::timestamptz
    {% if format_hint == 'iso_z' %}
    when {{ blank_to_null(expression) }} ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
        then replace({{ blank_to_null(expression) }}, 'Z', '+00')::timestamptz
    {% elif format_hint == 'slash_offset' %}
    when {{ blank_to_null(expression) }} ~ '^[0-9]{4}/[0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [+-][0-9]{4}$'
        then replace(
            left({{ blank_to_null(expression) }}, length({{ blank_to_null(expression) }}) - 2)
                || ':' || right({{ blank_to_null(expression) }}, 2),
            '/', '-'
        )::timestamptz
    {% elif format_hint == 'epoch' %}
    when {{ blank_to_null(expression) }} ~ '^[0-9]+$'
        then to_timestamp({{ blank_to_null(expression) }}::double precision)
    {% endif %}
    else null::timestamptz
end
{%- endmacro %}
