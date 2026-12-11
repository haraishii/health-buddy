-- Scan Meal photo follow-ups.

-- Drinks are logged in ml; the amount stays in grams (1 ml is taken as 1 g). NULL for older rows and for
-- items logged without a weight; the API then derives the unit from the food.
ALTER TABLE meal_logs ADD COLUMN amount_unit text CHECK (amount_unit IN ('g', 'ml'));

-- A save of a reviewed photo carries a batch id, so a save retried after a timeout is not logged twice.
ALTER TABLE meal_logs ADD COLUMN batch_id uuid;
CREATE INDEX meal_logs_batch_idx ON meal_logs (user_id, batch_id) WHERE batch_id IS NOT NULL;

CREATE TABLE meal_batches (
    user_id    bigint NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    batch_id   uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, batch_id)
);
ALTER TABLE meal_batches ENABLE ROW LEVEL SECURITY;

-- Photo analyses per user per day (UTC), for the optional PHOTO_DAILY_LIMIT.
CREATE TABLE photo_usage (
    user_id bigint NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    day     date NOT NULL,
    count   integer NOT NULL,
    PRIMARY KEY (user_id, day)
);
ALTER TABLE photo_usage ENABLE ROW LEVEL SECURITY;
