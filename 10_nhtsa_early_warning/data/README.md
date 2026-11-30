# Data - NHTSA Flat Files

## Source

NHTSA Office of Defects Investigation (ODI) bulk flat files, downloaded 2026-10-30. Public domain. Dataset records:

- Recalls: https://catalog.data.gov/dataset/nhtsas-office-of-defects-investigation-odi-recalls-nhtsa-api
- Complaints: https://catalog.data.gov/dataset/nhtsas-office-of-defects-investigation-odi-complaints-nhtsa-api-b17cc

Files are tab-delimited with dates in YYYYMMDD format. The complaints and investigations files have no header row.

## Field layouts

NHTSA's layouts for the two core files are saved in the repository:

- Complaints: [`docs/data_dictionary/CMPL.txt`](../docs/data_dictionary/CMPL.txt)
- Recalls: [`docs/data_dictionary/RCL.txt`](../docs/data_dictionary/RCL.txt)

The investigations layout is not saved because that file is not used.

## Files

| Table | File | Bytes | Rows | Fields | Date range |
|---|---|---|---|---|---|
| complaints | FLAT_CMPL.txt | 1,616,859,222 | 2,261,650 | 51 | 1995-01-01 to 2026-10-28 by date received (LDATE, field 17); 1,511,009 rows received 2010 or later |
| recalls | FLAT_RCL_POST_2010.txt | 312,675,150 | 247,021 | 29 | 2010-01-01 to 2026-10-27 (report received date); 15,368 distinct campaigns |
| investigations (not used) | FLAT_INV.txt | 390,689,692 | 154,455 | 11 | 1972-03-10 to 2026-10-23 by open date (ODATE, field 7); 5,354 distinct IDs |

Every row in all three files has the expected field count.

Notes:
- Row counts are records. `wc -l` reports 154,454 for `FLAT_INV.txt` because its last line has no trailing newline.
- Recalls and investigations have several rows per event (one per vehicle and component), so count distinct campaign or investigation IDs, not rows.
- 110,144 complaints (4.9%) have a blank failure date. All of them were received before 2010, so none fall in the 2010-and-later analysis window. The received date (LDATE) is never blank.
- Complaints carry two record dates: LDATE (field 17) is the date NHTSA received the complaint, and DATEA (field 16) is the date it was added to the file. They differ on 212,864 rows, so the choice of date matters for spike timing.

## Known data caveats

Found while profiling the data (Q2). Query: [`sql/q2_component_crosswalk.sql`](../sql/q2_component_crosswalk.sql).

- **Component fields are colon-delimited hierarchies** (`compdesc` in complaints, `compname` in recalls). The top level is the text before the first colon. Commas, slashes, and semicolons are part of names, not separators.
- **Complaint and recall labels are not aligned.** Complaints adopted new-style top-level labels from September 2011, while recalls kept the old ones, so labels are matched through a family crosswalk, not by name.
- **26 complaints in the analysis window have no component label** (`compdesc` is NULL).
- **Complaint IDs are unique.** `CMPLID` has no duplicates in the analysis window, so each row is one complaint.
- **Recall type.** `RCLTYPECD` is one of V (vehicle), E (equipment), C (child restraint), or T (tire). Each campaign has exactly one type.
- **Complaint product type.** `PROD_TYPE` is one of V (vehicle), T (tires), E (equipment), or C (child restraint). A few rows are NULL.
- **NHTSA system update, May to June 2021.** The complaint dictionary notes that after the update, blank Y/N fields show N, blank numeric fields show 0, and make, model, and component names may reflect changes made over time. Whether this explains any of the label differences above has not been tested.

## Not used

`RCL_FROM_2015_2019.csv` and `RCL_FROM_2020_2024.csv` are a recall document index (ID, document name, make, model, model year, summary text). They have no dates, components, or unit counts, so they are not part of this analysis.

## Reproducing

Raw files live in `data/raw/` and are gitignored. To rebuild, download the same files from NHTSA and confirm that byte sizes and row counts match the table above, then run `sql/q1_loaded_raw_tables.sql` from the project root to load them into DuckDB. Later downloads will contain newer records, so counts will differ; record the new download date and counts if you refresh.