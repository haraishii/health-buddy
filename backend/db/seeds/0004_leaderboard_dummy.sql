-- Provisional Daily Leaderboard settings (PRD "Daily Leaderboard", open decisions 1 and 2), next to the
-- Health Score weights in 0003. DUMMY: the team has not approved the weights yet. The Go code uses these same
-- numbers as defaults when a key is missing, so the leaderboard works without this file.
-- app_defaults.value is numeric, so the ranking metric and the sample-player switch are 0/1 flags.
INSERT INTO app_defaults (key, value, notes) VALUES
('leaderboard_weight_exercise', 25, 'Placeholder: Daily Points for reaching the exercise minutes target'),
('leaderboard_weight_protein', 20, 'Placeholder: Daily Points for reaching the protein target'),
('leaderboard_weight_steps', 15, 'Placeholder: Daily Points for reaching the steps target'),
('leaderboard_weight_water', 15, 'Placeholder: Daily Points for reaching the water target'),
('leaderboard_weight_sleep', 15, 'Placeholder: Daily Points for sleep inside the recommended range'),
('leaderboard_weight_stress', 10, 'Placeholder: Daily Points for one stress check-in (any rating)'),
('leaderboard_rank_by_health_score', 0, '0 = rank by Daily Points (Health Score breaks ties), 1 = rank by Health Score only'),
('leaderboard_sample_players_enabled', 1, '1 = show the DUMMY sample players on the leaderboard, 0 = hide them')
ON CONFLICT (key) DO NOTHING;
