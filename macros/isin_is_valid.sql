{% macro isin_is_valid(expression) -%}
(
    {{ expression }} is not null
    and {{ expression }} ~ '^[A-Z]{2}[A-Z0-9]{9}[0-9]$'
    and (
        select (
            (10 - (sum(
                case
                    when ((length(expanded_body) - digit_position) % 2) = 0
                        then (digits.digit::integer * 2) / 10 + (digits.digit::integer * 2) % 10
                    else digits.digit::integer
                end
            ) % 10)) % 10
        ) = case
            when right({{ expression }}, 1) ~ '^[0-9]$' then right({{ expression }}, 1)::integer
            else -1
        end
        from (
            select expanded_body
            from (
                select string_agg(
                    case
                        when character ~ '^[A-Z]$' then (ascii(character) - 55)::text
                        else character
                    end,
                    '' order by character_position
                ) as expanded_body
                from regexp_split_to_table(left({{ expression }}, 11), '') with ordinality
                    as characters(character, character_position)
            ) body
        ) expanded
        cross join lateral regexp_split_to_table(expanded.expanded_body, '') with ordinality
            as digits(digit, digit_position)
    )
)
{%- endmacro %}
