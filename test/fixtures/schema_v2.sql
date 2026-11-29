-- Frozen schema v2 fixture, without Phase 4 columns.
CREATE TABLE tournaments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            game TEXT NOT NULL,
            format TEXT NOT NULL,
            team_size INTEGER NOT NULL,
            players TEXT NOT NULL,
            finished INTEGER NOT NULL DEFAULT 0 CHECK (finished IN (0, 1)),
            winner_only INTEGER NOT NULL CHECK (winner_only IN (0, 1)),
            show_stats INTEGER NOT NULL CHECK (show_stats IN (0, 1)),
            win_points TEXT NOT NULL,
            draw_points TEXT NOT NULL,
            loss_points TEXT NOT NULL
          );
CREATE TABLE players (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tournament_id INTEGER NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
      name TEXT NOT NULL CHECK(length(trim(name)) > 0),
      name_key TEXT NOT NULL,
      UNIQUE(tournament_id, name_key), UNIQUE(id, tournament_id)
    );
CREATE TABLE matches (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tournament_id INTEGER NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
      status TEXT NOT NULL CHECK(status IN ('scheduled', 'completed')),
      played_at TEXT NOT NULL,
      home_club TEXT NOT NULL DEFAULT '', away_club TEXT NOT NULL DEFAULT '',
      UNIQUE(id, tournament_id)
    );
CREATE TABLE match_participants (
      match_id INTEGER NOT NULL,
      tournament_id INTEGER NOT NULL,
      player_id INTEGER NOT NULL,
      side INTEGER NOT NULL CHECK(side IN (0, 1)),
      position INTEGER NOT NULL CHECK(position >= 0),
      PRIMARY KEY(match_id, player_id), UNIQUE(match_id, side, position),
      FOREIGN KEY(match_id, tournament_id) REFERENCES matches(id, tournament_id) ON DELETE CASCADE,
      FOREIGN KEY(player_id, tournament_id) REFERENCES players(id, tournament_id)
    );
CREATE TABLE match_results (
      match_id INTEGER PRIMARY KEY,
      tournament_id INTEGER NOT NULL,
      home_score INTEGER, away_score INTEGER,
      winner_side INTEGER CHECK(winner_side IN (0, 1)),
      FOREIGN KEY(match_id, tournament_id) REFERENCES matches(id, tournament_id) ON DELETE CASCADE,
      CHECK((home_score IS NOT NULL AND away_score IS NOT NULL
        AND home_score >= 0 AND away_score >= 0 AND winner_side IS NULL)
        OR (home_score IS NULL AND away_score IS NULL AND winner_side IS NOT NULL))
    );
CREATE INDEX matches_history ON matches(tournament_id, played_at DESC, id DESC);
CREATE INDEX participants_player ON match_participants(player_id, tournament_id);
