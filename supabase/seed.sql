-- AgriSmart AI - starting reference data.
-- Scheme facts were checked on 2 Dec 2026; recheck before a demo.
-- Fertilizer doses below are SAMPLE values: confirm every row with PJTSAU / your agriculture officer.

insert into public.schemes (id, name, name_hi, category, state, summary, benefit, eligibility, official_url, status_url, status, eligibility_rules, last_checked, source) values
('pm-kisan', 'PM-KISAN', 'पीएम-किसान', 'income', null,
 'Income support paid straight to the bank account.', '₹6,000 a year in 3 instalments of ₹2,000',
 'Landholding farmer families; higher-income groups excluded', 'https://pmkisan.gov.in', 'https://pmkisan.gov.in', 'active',
 '{"needs_land": true}', '2026-12-02', 'pmkisan.gov.in'),
('pmfby', 'Pradhan Mantri Fasal Bima Yojana', 'प्रधानमंत्री फसल बीमा योजना', 'insurance', null,
 'Crop insurance for notified crops in notified areas.', 'Farmer pays at most 2% (kharif), 1.5% (rabi food and oilseed), 5% (commercial and horticultural)',
 'Farmers growing notified crops in notified areas', 'https://pmfby.gov.in', 'https://pmfby.gov.in', 'active',
 '{"needs_crop": true}', '2026-12-02', 'PIB, Aug 2026'),
('kcc', 'Kisan Credit Card', 'किसान क्रेडिट कार्ड', 'credit', null,
 'Short-term crop loans at a subsidised rate.', 'Up to ₹3 lakh at 7%; 4% with prompt repayment',
 'Farmers, including tenant farmers and SHGs', 'https://myscheme.gov.in/schemes/kcc', null, 'active',
 '{}', '2026-12-02', 'RBI circular, Jan 2026'),
('pm-kmy', 'PM Kisan Maandhan Yojana', 'प्रधानमंत्री किसान मानधन योजना', 'pension', null,
 'Pension for small and marginal farmers.', '₹3,000 a month from age 60; farmer pays ₹55–200 a month',
 'Small and marginal farmers (up to 2 ha), aged 18–40', null, null, 'active',
 '{"max_acres": 4.94, "age_band": "18-40"}', '2026-12-02', 'PIB FAQ'),
('soil-health-card', 'Soil Health Card', 'मृदा स्वास्थ्य कार्ड', 'soil', null,
 'Free soil test with fertilizer advice.', 'Free test; a new card every 3 years',
 'All farmers', 'https://soilhealth.dac.gov.in', 'https://soilhealth.dac.gov.in', 'active',
 '{}', '2026-12-02', 'PIB factsheet'),
('pmksy-pdmc', 'PMKSY – Per Drop More Crop', 'प्रति बूंद अधिक फसल', 'irrigation', null,
 'Subsidy for drip and sprinkler irrigation.', '55% of unit cost (small and marginal), 45% (others), up to 5 ha',
 'Farmers installing micro-irrigation', 'https://www.myscheme.gov.in/schemes/pmksypdmc', null, 'active',
 '{"water_sources": ["borewell", "well", "canal", "tank"]}', '2026-12-02', 'PIB, Aug 2026'),
('pm-kusum', 'PM-KUSUM (solar pumps)', 'पीएम-कुसुम', 'energy', null,
 'Subsidy on solar irrigation pumps.', 'Centre 30% + state at least 30% of pump cost (general states)',
 'Farmers with diesel or grid-connected pumps', 'https://mnre.gov.in/pradhan-mantri-kisan-urja-suraksha-evam-utthaan-mahabhiyaan-pm-kusum/', null, 'verify',
 '{"water_sources": ["borewell", "well"]}', '2026-12-02', 'MNRE; deadline extension Apr 2026'),
('e-nam', 'e-NAM', 'ई-नाम', 'market', null,
 'Sell produce online through integrated mandis.', 'Online trading across 1,656 mandis (March 2026)',
 'Farmers selling through integrated mandis', 'https://enam.gov.in/web/', null, 'active',
 '{}', '2026-12-02', 'PIB, Apr 2026'),
('rythu-bharosa', 'Rythu Bharosa', 'रैथु भरोसा', 'income', 'Telangana',
 'Telangana investment support per acre.', '₹12,000 per acre a year (₹6,000 per season)',
 'Landowners with cultivable land in Bhu Bharati records', 'https://rythubharosa.telangana.gov.in', 'https://rythubharosa.telangana.gov.in', 'active',
 '{"state": "Telangana", "needs_land": true}', '2026-12-02', 'News reports, Mar 2026'),
('rythu-bima', 'Rythu Bima', 'रैथु बीमा', 'insurance', 'Telangana',
 'Telangana group life insurance for farmers.', '₹5 lakh life cover; premium paid by the state',
 'Pattadar farmers aged 18–59', 'https://myscheme.gov.in/schemes/rythu-bima', null, 'verify',
 '{"state": "Telangana", "age_band": "18-59"}', '2026-12-02', 'Status unclear (Telangana Today, Oct 2026)')
on conflict (id) do nothing;

insert into public.scheme_events (scheme_id, type, title, event_date, season) values
('pmfby', 'deadline', 'PMFBY rabi enrolment closes (indicative; district dates vary)', '2026-12-31', 'rabi'),
('pm-kisan', 'instalment', 'PM-KISAN instalment window (Dec–Mar): check payment', '2026-12-01', null),
('pm-kisan', 'instalment', 'PM-KISAN instalment window (Apr–Jul): check payment', '2027-04-01', null),
('pmfby', 'deadline', 'PMFBY kharif enrolment closes (indicative; district dates vary)', '2027-07-31', 'kharif');

insert into public.fertilizer_rules (crop, soil_type, season, n_kg_acre, p2o5_kg_acre, k2o_kg_acre, n_splits, method, source) values
('rice', 'any', 'any', 48, 24, 16, '[{"stage":"Transplanting","share":0.34},{"stage":"Tillering","share":0.33},{"stage":"Panicle initiation","share":0.33}]', 'Broadcast in standing water', 'SAMPLE — confirm with PJTSAU'),
('maize', 'any', 'any', 72, 24, 24, '[{"stage":"Sowing","share":0.34},{"stage":"Knee-high","share":0.33},{"stage":"Tasselling","share":0.33}]', 'Band placement', 'SAMPLE — confirm with PJTSAU'),
('cotton', 'any', 'any', 48, 24, 24, '[{"stage":"Sowing","share":0.25},{"stage":"Square formation","share":0.5},{"stage":"Flowering","share":0.25}]', 'Band placement', 'SAMPLE — confirm with PJTSAU'),
('groundnut', 'any', 'any', 8, 16, 20, '[{"stage":"Sowing","share":1.0}]', 'Basal at sowing', 'SAMPLE — confirm with PJTSAU')
on conflict (crop, soil_type, season) do nothing;

-- Sample mandi prices so the price screen has a 7-day trend before the daily import runs.
insert into public.market_prices (state, district, market, commodity, variety, min_price, max_price, modal_price, arrival_date, source) values
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1900, 2150, 2040, '2026-11-26', 'SAMPLE'),
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1920, 2160, 2060, '2026-11-27', 'SAMPLE'),
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1910, 2150, 2050, '2026-11-28', 'SAMPLE'),
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1950, 2190, 2090, '2026-11-29', 'SAMPLE'),
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1940, 2180, 2080, '2026-11-30', 'SAMPLE'),
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1930, 2170, 2070, '2026-12-01', 'SAMPLE'),
('Telangana', 'Warangal', 'Warangal', 'Paddy', 'Common', 1980, 2240, 2150, '2026-12-02', 'SAMPLE')
on conflict do nothing;
