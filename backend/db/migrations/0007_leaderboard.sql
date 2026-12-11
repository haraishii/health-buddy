-- Daily Leaderboard (PRD "Daily Leaderboard (Home tab)", version 2).

-- Profile > "Show me on the leaderboard". Opted-out users are hidden from others but still see their own points.
-- No name column is added: the display name is built in Go from users.name (first word + last initial).
ALTER TABLE users ADD COLUMN leaderboard_opt_in boolean NOT NULL DEFAULT true;

-- Sample competitors so the board is not empty while there are few real users. The API always returns them
-- with is_sample = true and the app shows a "Sample" tag. Their daily points are generated in Go from skill,
-- the date and the time of day. app_defaults.leaderboard_sample_players_enabled = 0 hides them.
CREATE TABLE leaderboard_sample_players (
    id           text PRIMARY KEY CHECK (id ~ '^SP[0-9]{2,}$'),
    display_name text NOT NULL,
    avatar_seed  text NOT NULL,
    skill        numeric(3, 2) NOT NULL CHECK (skill BETWEEN 0 AND 1)
);
ALTER TABLE leaderboard_sample_players ENABLE ROW LEVEL SECURITY;

-- DUMMY data: 19 fictional players, not real people. They are inserted here and not in seeds/,
-- because seeds stop loading when SEED_DUMMY_DATA is false and the board would lose them.
INSERT INTO leaderboard_sample_players (id, display_name, avatar_seed, skill) VALUES
('SP01', 'Raka P.', 'sample-01', 0.92),
('SP02', 'Sekar W.', 'sample-02', 0.88),
('SP03', 'Dimas A.', 'sample-03', 0.84),
('SP04', 'Laras N.', 'sample-04', 0.80),
('SP05', 'Bayu S.', 'sample-05', 0.77),
('SP06', 'Nadia F.', 'sample-06', 0.74),
('SP07', 'Galih R.', 'sample-07', 0.71),
('SP08', 'Putri K.', 'sample-08', 0.68),
('SP09', 'Fajar H.', 'sample-09', 0.65),
('SP10', 'Intan M.', 'sample-10', 0.62),
('SP11', 'Yoga D.', 'sample-11', 0.59),
('SP12', 'Ayu L.', 'sample-12', 0.56),
('SP13', 'Rizky T.', 'sample-13', 0.53),
('SP14', 'Melati J.', 'sample-14', 0.50),
('SP15', 'Teguh B.', 'sample-15', 0.46),
('SP16', 'Wulan C.', 'sample-16', 0.42),
('SP17', 'Arif G.', 'sample-17', 0.38),
('SP18', 'Dewi E.', 'sample-18', 0.34),
('SP19', 'Hendra V.', 'sample-19', 0.30);
