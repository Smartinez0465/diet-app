-- PROPOSAL (not applied). Adds a nullable MyPlate-style category to food_logs.
alter table food_logs add column if not exists category text
  check (category in ('fruits','vegetables','grains','protein','dairy','other'));

-- Maps a food name to a group. Rules are tried in this order:
--   1. Text after " with " is ignored ("yogurt with strawberries" is a yogurt).
--   2. Mixed dishes, sweets, snacks, soups and sodas are 'other'.
--   3. A few phrases whose words would mislead (almond milk, green beans).
--   4. Otherwise the LAST food word wins ("strawberry yogurt" is dairy,
--      "banana bread" is grains). Only whole words count, so "goat" is not "oat".
--   5. No food word: 'other'.
-- It is a keyword guess: review the results before relying on them.
create or replace function myplate_category(name text) returns text
language sql immutable as $$
  with food as (
    select regexp_replace(lower(coalesce(name, '')), '\s+with\s.*$', '') as n
  )
  select case
    when n ~ '\m(pizzas?|burgers?|hamburgers?|cheeseburgers?|sandwich(es)?|burritos?|tacos?|soups?|pies?|cakes?|cookies?|brownies?|donuts?|doughnuts?|cand(y|ies)|chips|crisps|sodas?|cola|bars?|ice cream|dr\.? pepper)\M' then 'other'
    when n ~ '\msoy ?milk\M' then 'dairy'
    when n ~ '\m(almond|oat|rice|coconut|cashew) ?milk\M' then 'other'
    when n ~ '\m(peanut|almond|cashew) butter\M' then 'protein'
    -- Butter and cream (including cream cheese) are not in the MyPlate dairy group.
    when n ~ '\m(butter|cream|creamer|cream cheese)\s*$' then 'other'
    when n ~ '\m((green|snap|string) beans?|(bell|green|red|yellow) peppers?|(garden|green|side) salad)\M' then 'vegetables'
    else coalesce((
      select g.grp
      from regexp_split_to_table(n, '[^a-z]+') with ordinality as w(word, pos)
      cross join lateral (select case
        when w.word ~ '^(apple|pineapple|banana|[a-z]*berr(y|ies)|cherr(y|ies)|orange|grape|grapefruit|[a-z]*melon|mango(es)?|peach(es)?|pear|plum|kiwi|fruit)s?$' then 'fruits'
        when w.word ~ '^(broccoli|spinach|carrot|lettuce|tomato(es)?|peppers|onion|cucumber|kale|vegetable|veggie|eggplant|squash|zucchini|potato(es)?|corn|cauliflower|celery|mushroom|asparagus|cabbage)s?$' then 'vegetables'
        when w.word ~ '^([a-z]*bread|rice|pasta|spaghetti|oat|oatmeal|cereal|tortilla|noodle|cracker|wheat|quinoa|bagel|flake|granola|couscous|barley)s?$' then 'grains'
        when w.word ~ '^(chicken|beef|pork|turkey|[a-z]*fish|salmon|tuna|shrimp|egg|bean|lentil|tofu|tempeh|nut|peanut|almond|cashew|walnut|pecan|pistachio|steak|ham|bacon|sausage|meatball)s?$' then 'protein'
        when w.word ~ '^(milk|buttermilk|cheese|yogurt|yoghurt|kefir)s?$' then 'dairy'
      end as grp) g
      where g.grp is not null
      order by w.pos desc
      limit 1
    ), 'other')
  end
  from food
$$;

-- Backfill (run manually after review):
-- update food_logs set category = myplate_category(food_name) where category is null;
-- App usage: AddFoodScreen sends category: myplate_category-equivalent in JS (or DB trigger);
-- HomeScreen groups today's entries by category to render a MyPlate-style breakdown.
