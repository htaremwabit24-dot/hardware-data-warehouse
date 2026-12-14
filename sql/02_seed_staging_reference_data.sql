-- =====================================================================
-- 02 Seed staging reference data
-- Six branches, 48 products, 10 suppliers, 24 employees (4 per branch),
-- 120 customers, 5 payment methods, 4 sales channels.
-- Currency: UGX. Prices/costs are realistic Ugandan hardware prices.
-- All branches opened and staff hired BEFORE 2016 so that 10 years of
-- transactions (2016-2025) are valid for every branch/employee.
-- NOTE: no BEGIN/COMMIT here - the migrate script (scripts/migrate.mjs)
-- and SQL consoles run each file as one atomic unit; this also keeps the
-- file usable in serverless Postgres consoles (Vercel/Neon deployment).
-- =====================================================================

-- ---- Six branches ----------------------------------------------------
INSERT INTO staging.branch_src
    (branch_id, branch_name, city, region, address, manager_name, phone, email, opening_date) VALUES
 ('BR001','Kampala Road (Head Office)','Kampala','Central',  'Plot 12 Kampala Road','David Kato',        '+256 414 000 001','kampala@hardwareshop.example','2009-03-02'),
 ('BR002','Ntinda Branch',             'Kampala','Central',  'Ntinda Shopping Centre, Plot 4','Peter Mugisha','+256 414 000 002','ntinda@hardwareshop.example','2011-06-12'),
 ('BR003','Mukono Branch',             'Mukono', 'Central',  'Mukono Town, Main Street','Samuel Wasswa',  '+256 414 000 003','mukono@hardwareshop.example','2012-01-20'),
 ('BR004','Jinja Branch',              'Jinja',  'Eastern',  'Jinja Main Street, Plot 27','Joseph Okello', '+256 414 000 004','jinja@hardwareshop.example','2013-09-07'),
 ('BR005','Mbarara Branch',            'Mbarara','Western',  'High Street, Mbarara Town','Kenneth Tumusiime','+256 414 000 005','mbarara@hardwareshop.example','2014-11-15'),
 ('BR006','Gulu Branch',               'Gulu',   'Northern', 'Gulu Main Street, Plot 9','Robert Lugoloobi','+256 414 000 006','gulu@hardwareshop.example','2015-04-25');

-- ---- Payment methods & sales channels --------------------------------
INSERT INTO staging.payment_method_src (payment_code, payment_name) VALUES
 ('CASH','Cash'), ('MOBILE_MONEY','Mobile Money'), ('CARD','Card'),
 ('BANK_TRANSFER','Bank Transfer'), ('CREDIT','Customer Credit');

INSERT INTO staging.sales_channel_src (channel_code, channel_name) VALUES
 ('STORE','Walk-in Store'), ('PHONE','Phone Order'),
 ('ONLINE','Online Order'), ('WHOLESALE','Wholesale Delivery');

-- ---- Suppliers --------------------------------------------------------
INSERT INTO staging.supplier_src
    (supplier_id, supplier_name, contact_person, phone, email, city, payment_terms_days, supplier_rating) VALUES
 ('SUP001','Uganda Steel Works Ltd',        'Brian Kato',     '+256 772 100 001','sales@ugsteels.example',   'Kampala',30,4.6),
 ('SUP002','Nile Building Materials Ltd',   'Grace Namono',   '+256 772 100 002','orders@nilematerials.example','Jinja',30,4.4),
 ('SUP003','Kampala Hardware Distributors Ltd','James Ssemakula','+256 772 100 003','sales@khd.example',     'Kampala',21,4.5),
 ('SUP004','Roofing & Sheet Metals Ltd',    'Paul Mugisha',   '+256 772 100 004','info@roofingmetals.example','Kampala',30,4.7),
 ('SUP005','Premier Electrical Supplies Ltd','Sarah Achieng', '+256 772 100 005','orders@premierelect.example','Kampala',14,4.3),
 ('SUP006','AquaFlow Plumbing Ltd',         'Daniel Wasswa',  '+256 772 100 006','sales@aquaflow.example',   'Kampala',21,4.2),
 ('SUP007','Paints & Coatings Uganda Ltd',  'Ruth Nakato',    '+256 772 100 007','sales@paintcoatings.example','Kampala',30,4.4),
 ('SUP008','Tools & Equipment International Ltd','Michael Kato','+256 772 100 008','orders@toolsintl.example','Kampala',45,4.1),
 ('SUP009','Safety Gear Ltd',               'Jane Mbabazi',   '+256 772 100 009','sales@safetygear.example', 'Kampala',21,4.6),
 ('SUP010','Timber & Construction Supplies Ltd','Samuel Kato','+256 772 100 010','info@timberconstruct.example','Mukono',30,3.9);

-- ---- Products: 48 items, 6 per category -------------------------------
INSERT INTO staging.product_src
    (product_sku, product_name, brand, category, subcategory, unit_of_measure, unit_cost, list_price, warranty_months) VALUES
 -- Power & Hand Tools
 ('HW-T001','Claw Hammer 16oz','SteelCore','Power & Hand Tools','Hand Tools','Each',18000,32000,6),
 ('HW-T002','Cordless Drill Driver 18V','VoltEdge','Power & Hand Tools','Power Tools','Each',165000,285000,24),
 ('HW-T003','Angle Grinder 100mm','ToolMax','Power & Hand Tools','Power Tools','Each',95000,165000,12),
 ('HW-T004','Adjustable Wrench Set 8 inch','SteelCore','Power & Hand Tools','Hand Tools','Set',42000,75000,12),
 ('HW-T005','Tape Measure 5m','ToolMax','Power & Hand Tools','Measuring','Each',14000,26000,6),
 ('HW-T006','Screwdriver Set 12 piece','SteelCore','Power & Hand Tools','Hand Tools','Set',28000,52000,12),
 -- Plumbing & Sanitation
 ('HW-P001','PVC Pipe 110mm x 4m','AquaPro','Plumbing & Sanitation','Pipes','Length',38000,65000,12),
 ('HW-P002','Copper Pipe 15mm x 3m','AquaPro','Plumbing & Sanitation','Pipes','Length',72000,125000,24),
 ('HW-P003','Ball Valve 1/2 inch','AquaPro','Plumbing & Sanitation','Valves','Each',16000,28500,12),
 ('HW-P004','Ceramic Wash Basin','BuildStrong','Plumbing & Sanitation','Sanitaryware','Each',145000,250000,24),
 ('HW-P005','Shower Head Set','AquaPro','Plumbing & Sanitation','Sanitaryware','Set',34000,60000,12),
 ('HW-P006','Water Pump 0.5 HP','ToolMax','Plumbing & Sanitation','Pumps','Each',210000,360000,12),
 -- Electrical
 ('HW-E001','Copper Cable 2.5mm2 x 100m','VoltEdge','Electrical','Cables','Roll',185000,320000,24),
 ('HW-E002','LED Bulb 9W','VoltEdge','Electrical','Lighting','Each',8500,15000,12),
 ('HW-E003','Circuit Breaker 32A','VoltEdge','Electrical','Protection','Each',24000,42000,24),
 ('HW-E004','Distribution Board 12-way','VoltEdge','Electrical','Protection','Each',68000,118000,24),
 ('HW-E005','Extension Socket 4-gang','VoltEdge','Electrical','Sockets','Each',18000,32000,12),
 ('HW-E006','Wall Switch Double','VoltEdge','Electrical','Switches','Each',9500,17500,24),
 -- Paints & Finishes
 ('HW-PT001','Emulsion Paint White 20L','PaintMaster','Paints & Finishes','Paint','Tin',145000,245000,12),
 ('HW-PT002','Gloss Paint Blue 4L','PaintMaster','Paints & Finishes','Paint','Tin',48000,82000,12),
 ('HW-PT003','Primer Undercoat 20L','PaintMaster','Paints & Finishes','Paint','Tin',98000,168000,12),
 ('HW-PT004','Paint Roller Set','PaintMaster','Paints & Finishes','Accessories','Set',16000,28500,6),
 ('HW-PT005','Paint Brush Set 6 piece','PaintMaster','Paints & Finishes','Accessories','Set',12500,22000,6),
 ('HW-PT006','Waterproof Sealant 5L','PaintMaster','Paints & Finishes','Sealants','Tin',38000,65000,12),
 -- Building Materials
 ('HW-B001','Cement 50kg Bag','BuildStrong','Building Materials','Cement','Bag',32000,38500,3),
 ('HW-B002','Clay Brick','BuildStrong','Building Materials','Masonry','Piece',450,800,6),
 ('HW-B003','Concrete Block 6 inch','BuildStrong','Building Materials','Masonry','Piece',4500,7500,6),
 ('HW-B004','Roofing Sheet 32g x 3m','SteelCore','Building Materials','Roofing','Sheet',38000,64000,24),
 ('HW-B005','Building Sand','BuildStrong','Building Materials','Aggregates','Tonne',45000,68000,0),
 ('HW-B006','Concrete Admixture 1L','BuildStrong','Building Materials','Admixtures','Litre',18000,30000,12),
 -- Hardware & Fittings
 ('HW-H001','Door Hinges Pair','SteelCore','Hardware & Fittings','Hinges','Pair',12000,21000,12),
 ('HW-H002','Padlock 50mm','SafeGuard','Hardware & Fittings','Security','Each',14000,24000,12),
 ('HW-H003','Nails 4 inch 1kg','SteelCore','Hardware & Fittings','Fasteners','Pack',6500,11000,6),
 ('HW-H004','Wood Screws Box 500 piece','SteelCore','Hardware & Fittings','Fasteners','Box',15000,26000,6),
 ('HW-H005','Door Handle Set','BuildStrong','Hardware & Fittings','Door Fittings','Set',28000,48000,24),
 ('HW-H006','Tower Bolt 8 inch','SteelCore','Hardware & Fittings','Door Fittings','Each',9000,16000,12),
 -- Safety & PPE
 ('HW-S001','Safety Helmet','SafeGuard','Safety & PPE','Head Protection','Each',22000,38000,12),
 ('HW-S002','Work Gloves Pair','SafeGuard','Safety & PPE','Hand Protection','Pair',8000,15000,6),
 ('HW-S003','Safety Boots Size 42','SafeGuard','Safety & PPE','Footwear','Pair',65000,110000,12),
 ('HW-S004','Reflective Jacket','SafeGuard','Safety & PPE','High Visibility','Each',28000,48000,12),
 ('HW-S005','Dust Mask Pack of 10','SafeGuard','Safety & PPE','Respiratory','Pack',12000,20000,6),
 ('HW-S006','Ear Muffs','SafeGuard','Safety & PPE','Hearing Protection','Each',18000,32000,12),
 -- Garden & Outdoor
 ('HW-G001','Garden Hose 15m','ToolMax','Garden & Outdoor','Irrigation','Each',32000,55000,12),
 ('HW-G002','Garden Spade','ToolMax','Garden & Outdoor','Hand Tools','Each',24000,42000,12),
 ('HW-G003','Hand Saw','SteelCore','Garden & Outdoor','Hand Tools','Each',18000,32000,12),
 ('HW-G004','Wheelbarrow','BuildStrong','Garden & Outdoor','Equipment','Each',85000,145000,12),
 ('HW-G005','Pruning Shears','ToolMax','Garden & Outdoor','Hand Tools','Each',16000,28000,12),
 ('HW-G006','Electric Lawn Mower','ToolMax','Garden & Outdoor','Equipment','Each',320000,540000,24);

-- ---- Employees: 4 per branch (Manager, Cashier, Sales Rep, Storekeeper)
INSERT INTO staging.employee_src
    (employee_id, first_name, last_name, role, branch_id, phone, email, hire_date) VALUES
 ('EMP001','David','Kato','Manager','BR001','+256 701 000 001','d.kato@hardwareshop.example','2016-02-01'),
 ('EMP002','Sarah','Nalwoga','Cashier','BR001','+256 702 000 002','s.nalwoga@hardwareshop.example','2018-05-14'),
 ('EMP003','James','Okello','Sales Representative','BR001','+256 703 000 003','j.okello@hardwareshop.example','2019-08-19'),
 ('EMP004','Grace','Achieng','Storekeeper','BR001','+256 704 000 004','g.achieng@hardwareshop.example','2020-01-06'),
 ('EMP005','Peter','Mugisha','Manager','BR002','+256 701 000 005','p.mugisha@hardwareshop.example','2017-09-03'),
 ('EMP006','Anna','Nambi','Cashier','BR002','+256 702 000 006','a.nambi@hardwareshop.example','2019-03-11'),
 ('EMP007','Michael','Ssentongo','Sales Representative','BR002','+256 703 000 007','m.ssentongo@hardwareshop.example','2020-06-22'),
 ('EMP008','Jane','Mbabazi','Storekeeper','BR002','+256 704 000 008','j.mbabazi@hardwareshop.example','2021-02-15'),
 ('EMP009','Samuel','Wasswa','Manager','BR003','+256 701 000 009','s.wasswa@hardwareshop.example','2019-04-08'),
 ('EMP010','Ruth','Namono','Cashier','BR003','+256 702 000 010','r.namono@hardwareshop.example','2020-10-26'),
 ('EMP011','Daniel','Kato','Sales Representative','BR003','+256 703 000 011','d.katod@hardwareshop.example','2021-07-12'),
 ('EMP012','Esther','Nakato','Storekeeper','BR003','+256 704 000 012','e.nakato@hardwareshop.example','2022-03-28'),
 ('EMP013','Joseph','Okello','Manager','BR004','+256 701 000 013','j.okelloj@hardwareshop.example','2020-11-16'),
 ('EMP014','Alice','Atim','Cashier','BR004','+256 702 000 014','a.atim@hardwareshop.example','2021-05-31'),
 ('EMP015','Brian','Kirabira','Sales Representative','BR004','+256 703 000 015','b.kirabira@hardwareshop.example','2022-08-09'),
 ('EMP016','Violet','Asiimwe','Storekeeper','BR004','+256 704 000 016','v.asiimwe@hardwareshop.example','2023-01-23'),
 ('EMP017','Kenneth','Tumusiime','Manager','BR005','+256 701 000 017','k.tumusiime@hardwareshop.example','2021-12-13'),
 ('EMP018','Margaret','Mukasa','Cashier','BR005','+256 702 000 018','m.mukasa@hardwareshop.example','2022-06-20'),
 ('EMP019','George','Byaruhanga','Sales Representative','BR005','+256 703 000 019','g.byaruhanga@hardwareshop.example','2023-02-27'),
 ('EMP020','Peace','Kakooza','Storekeeper','BR005','+256 704 000 020','p.kakooza@hardwareshop.example','2023-09-04'),
 ('EMP021','Robert','Lugoloobi','Manager','BR006','+256 701 000 021','r.lugoloobi@hardwareshop.example','2022-05-30'),
 ('EMP022','Mary','Achen','Cashier','BR006','+256 702 000 022','m.achen@hardwareshop.example','2022-10-17'),
 ('EMP023','Simon','Ochieng','Sales Representative','BR006','+256 703 000 023','s.ochieng@hardwareshop.example','2023-04-24'),
 ('EMP024','Susan','Lamunu','Storekeeper','BR006','+256 704 000 024','s.lamunu@hardwareshop.example','2023-11-06');

-- ---- Customers: 120 generated deterministically -----------------------
INSERT INTO staging.customer_src
    (customer_id, customer_type, first_name, last_name, phone, email,
     city, region, loyalty_member, segment, registration_date)
WITH first_names AS (
    SELECT fn, ord AS g
    FROM unnest(ARRAY['James','Mary','John','Sarah','David','Grace','Peter','Anna','Michael','Jane',
                      'Daniel','Ruth','Samuel','Esther','Joseph','Margaret','Brian','Alice','Kenneth','Violet'])
         WITH ORDINALITY AS t(fn, ord)
), last_names AS (
    SELECT ln, ord AS g
    FROM unnest(ARRAY['Mugisha','Okello','Kato','Nalwoga','Ssemakula','Achieng','Mbabazi','Kirabira','Nansubuga','Tumusiime',
                      'Wasswa','Nakato','Lugoloobi','Atim','Byaruhanga','Namono','Ssentongo','Kakooza','Asiimwe','Mukasa'])
         WITH ORDINALITY AS t(ln, ord)
), cities AS (
    SELECT city_name, ord AS g
    FROM unnest(ARRAY['Kampala','Wakiso','Mukono','Jinja','Mbarara','Gulu','Entebbe','Mbale'])
         WITH ORDINALITY AS t(city_name, ord)
), base AS (
    SELECT g AS seq FROM generate_series(1,120) AS g
)
SELECT
    'CUST' || lpad(b.seq::text, 4, '0'),
    CASE WHEN b.seq % 10 IN (6,7) THEN 'Contractor'
         WHEN b.seq % 10 = 8 THEN 'Corporate'
         WHEN b.seq % 10 = 9 THEN 'Institutional'
         ELSE 'Retail' END,
    fn.fn,
    ln.ln,
    '+256 7' || lpad((10 + (b.seq % 89))::text, 2, '0') || ' ' || lpad(((b.seq * 137) % 900000 + 100000)::text, 6, '0'),
    lower(fn.fn) || '.' || lower(ln.ln) || b.seq::text || '@example.com',
    c.city_name,
    CASE c.city_name WHEN 'Jinja' THEN 'Eastern' WHEN 'Mbale' THEN 'Eastern'
                     WHEN 'Mbarara' THEN 'Western'
                     WHEN 'Gulu' THEN 'Northern'
                     ELSE 'Central' END,
    (b.seq % 3 = 0),
    CASE WHEN b.seq % 10 IN (6,7) THEN 'Trade'
         WHEN b.seq % 10 = 8 THEN 'Key Account'
         WHEN b.seq % 10 = 9 THEN 'Institutional'
         WHEN b.seq % 3 = 0 THEN 'Loyal Retail'
         ELSE 'Regular Retail' END,
    DATE '2015-01-01' + ((b.seq * 37) % 365)   -- on the books before the 2016 warehouse horizon
FROM base b
JOIN first_names fn ON fn.g = ((b.seq - 1) % 20) + 1
JOIN last_names  ln ON ln.g = (((b.seq - 1) / 20) % 20) + 1
JOIN cities      c  ON c.g  = ((b.seq - 1) % 8) + 1;

-- Normalise hire dates into 2011-2015 (all staff employed before 2016 horizon)
UPDATE staging.employee_src e
   SET hire_date = DATE '2011-01-01' + (((substring(e.employee_id, 4))::int * 61) % 1500);

-- Employee hierarchy: every non-manager reports to their branch manager
UPDATE staging.employee_src e
   SET manager_employee_id = m.employee_id
  FROM staging.employee_src m
 WHERE m.branch_id = e.branch_id
   AND m.role = 'Manager'
   AND e.role <> 'Manager';

-- ---------------------------------------------------------------------
-- Product price history 2016-2025 (SCD Type 2 source).
-- product_src holds the 2025 catalogue; earlier years are deflated at
-- ~8%/year compound inflation to build a realistic price history.
-- ---------------------------------------------------------------------
INSERT INTO staging.product_price_history_src (product_sku, effective_from, unit_cost, list_price)
SELECT p.product_sku,
       make_date(y.yr, 1, 1),
       round((p.unit_cost  / power(1.08, 2025 - y.yr))::numeric, 2),
       round((p.list_price / power(1.08, 2025 - y.yr))::numeric, 2)
FROM staging.product_src p
CROSS JOIN generate_series(2016, 2025) AS y(yr);
