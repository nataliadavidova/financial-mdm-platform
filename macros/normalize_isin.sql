{% macro normalize_isin(expression) -%}
    nullif(
        regexp_replace(upper(btrim(cast({{ expression }} as text))), '[^A-Z0-9]', '', 'g'),
        ''
    )
{%- endmacro %}
