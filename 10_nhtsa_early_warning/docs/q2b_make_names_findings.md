# q2b findings: make-name (MAKETXT) profile

Run 2026-12-06 on tables rebuilt from `data/raw` with the q1 load settings (the .duckdb file was locked by VS Code). Row counts reconcile to `data/README.md`: 2,261,650 complaints, 1,511,009 in window, 247,021 recall rows, 15,368 campaigns.

Scope: complaints `PROD_TYPE = 'V'` and `LDATE` 2010-01-01 to 2026-10-28; recalls `RCLTYPECD = 'V'`.

## Headline results

- Complaint-side makes: 780 names, 1,487,417 complaints. Recall-side: 1,007 names, 16,074 make-campaign pairs (13,731 distinct campaigns; a campaign can list several makes).
- Names present in both tables: 460, carrying 99.66% of complaints and 89.4% of make-campaign pairs.
- Complaint-only: 320 names, 5,099 complaints (0.34%). Largest: UNKNOWN 3,487; PLYMOUTH 327; CHONGQING HUANSONG 83; UNKNOWN MANUFACTURER 58.
- Recall-only: 547 names, 1,706 make-campaign pairs (10.6%). Largest are bus, fire, ambulance and body builders: WEBASTO 111, UTILIMASTER 50, GLAVAL BUS 44, SPARTAN FIRE 40, VERMEER 38.
- Top makes spell identically across tables (FORD, CHEVROLET, TOYOTA, HONDA, JEEP, DODGE, NISSAN, HYUNDAI, KIA, CHRYSLER, GMC, VOLKSWAGEN, BMW, RAM, SUBARU, TESLA, MAZDA, PONTIAC, BUICK and others).
- Without the date window, complaint-only is 36,067 (1.65%), driven by pre-2010 brands (PLYMOUTH 14,733; UNKNOWN 10,041; GEO; EAGLE; DAEWOO). The earlier q2b queries had no window.

## Real spelling variants

| Group | Spellings (complaints / campaigns) |
|---|---|
| Mercedes-Benz | MERCEDES-BENZ 18,696 / 514; MERCEDES BENZ 9,431 / 34; MERCEDES-BENz 10 / 2; MERCEDES 7 / none |
| Thomas Built | THOMAS BUILT BUSES 40 / 216; THOMAS 15 / 5; THOMAS BUILT 1 / 11 |
| Small RV, trailer and body builders | FOUR WINDS / FOURWINDS, PRIME TIME / PRIME-TIME, HAUL MASTER / HAUL-MASTER, KZRV / KZ-RV, BIG DOG / BIGDOG, MID BUS / MID-BUS and others |

Mercedes matters because "MERCEDES BENZ" alone looks like heavy complaints with almost no recalls (9,431 vs 34).

Leading or trailing whitespace: 1 complaint name and 3 recall names (examples: HEARTLAND, HEIL, DEMERS).

Distinct names after cleaning: complaints 779 raw, 778 after UPPER(TRIM()), 767 after removing punctuation and spaces. Recalls 1,007, 1,002 and 990.

## Not variants (do not merge by prefix)

BLUECAR is not BLUE BIRD. FORETRAVEL is not FOREST RIVER. MERCURY is not MERCEDES. MERCEDES-MAYBACH (26 / 32) and MERCEDES ROYALE (31 / 1) are left separate pending a decision.
