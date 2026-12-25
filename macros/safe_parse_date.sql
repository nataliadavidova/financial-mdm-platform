{% macro safe_parse_date(expression, format_hint) -%}
case
    when {{ blank_to_null(expression) }} is null then null::date
    {% if format_hint == 'iso' %}
    when {{ blank_to_null(expression) }} ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
        then to_date({{ blank_to_null(expression) }}, 'YYYY-MM-DD')
    {% elif format_hint == 'slash' %}
    when {{ blank_to_null(expression) }} ~ '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'
        then to_date({{ blank_to_null(expression) }}, 'YYYY/MM/DD')
    {% endif %}
    else null::date
end
{%- endmacro %}
