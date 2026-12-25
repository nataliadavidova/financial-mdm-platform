{% macro blank_to_null(expression) -%}
    nullif(btrim(cast({{ expression }} as text)), '')
{%- endmacro %}
