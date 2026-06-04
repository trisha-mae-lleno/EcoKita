const Map<String, Map<String, List<String>>> philippineLocations = {
  'Agusan del Norte': {
    'Butuan City': ['Libertad', 'Doongan', 'Villa Kananga', 'Pangabugan', 'San Vicente'],
    'Cabadbaran City': ['Poblacion 1', 'Poblacion 2', 'Bayabas', 'Calamba'],
  },
  'Agusan del Sur': {
    'Prosperidad': ['Poblacion', 'Patin-ay', 'San Joaquin', 'Magsaysay'],
    'Bayugan City': ['Taglatawan', 'Poblacion', 'Fili', 'Maygatasan'],
  },
  'Basilan': {
    'Isabela City': ['Begang', 'Binuangan', 'Tabiawan', 'Tampalan', 'Port Area'],
    'Lamitan City': ['Poblacion', 'Maligaya', 'Sabong', 'Sensig'],
  },
  'Bukidnon': {
    'Malaybalay City': ['Casisang', 'Sumpong', 'San Jose', 'Aglayan', 'Poblacion'],
    'Valencia City': ['Poblacion', 'Bagontaas', 'Lurugan', 'Guinoyoran'],
  },
  'Camiguin': {
    'Mambajao': ['Poblacion', 'Anito', 'Tupsan', 'Yumbing', 'Bug-ong'],
    'Mahinog': ['Poblacion', 'Benoni', 'San Roque', 'Hubangon'],
  },
  'Cotabato': {
    'Kidapawan City': ['Poblacion', 'Lanao', 'Sudapin', 'Singao', 'Paco'],
    'Midsayap': ['Poblacion', 'Villarica', 'Sadaan', 'Agriculture'],
  },
  'Davao de Oro': {
    'Nabunturan': ['Poblacion', 'Cabidianan', 'Mainit', 'Basak', 'Katipunan'],
    'Compostela': ['Poblacion', 'Maparat', 'Gabi', 'San Miguel'],
  },
  'Davao del Norte': {
    'Tagum City': ['Apokon', 'Mankilam', 'Visayan Village', 'Magugpo East', 'San Miguel'],
    'Panabo City': ['Gredu', 'Poblacion', 'San Francisco', 'Salvacion'],
    'Samal City': ['Babak', 'Peñaplata', 'Kaputian', 'Tambo'],
  },
  'Davao del Sur': {
    'Davao City': ['Bucana (Brgy. 76-A)', 'Buhangin Proper', 'Toril Proper', 'Talomo Proper', 'Cabantian'],
    'Digos City': ['Zone 1', 'Zone 2', 'Tres de Mayo', 'Rizal', 'Aplaya'],
    'Santa Cruz': ['Zone I', 'Zone II', 'Astorga', 'Bato', 'Coronon'],
  },
  'Davao Occidental': {
    'Malita': ['Poblacion', 'Buhangin', 'Culaman', 'Mana', 'Lais'],
    'Don Marcelino': ['Poblacion', 'Kinanga', 'Lawa', 'Baluntaya'],
  },
  'Davao Oriental': {
    'Mati City': ['Dahican', 'Central', 'Badas', 'Matiao', 'Sainz'],
    'Lupon': ['Poblacion', 'Bagumbayan', 'Macangao', 'Tagugpo'],
  },
  'Dinagat Islands': {
    'San Jose': ['Poblacion', 'Cuarinta', 'Magsaysay', 'Justiniana'],
    'Cagdianao': ['Poblacion', 'Cabunga-an', 'Rizal', 'Tigbao'],
  },
  'Lanao del Norte': {
    'Iligan City': ['Tubod', 'Tibanga', 'Pala-o', 'Del Carmen', 'Hinaplanon'],
    'Tubod': ['Poblacion', 'Baroy', 'Malingao', 'Tanguegue'],
  },
  'Lanao del Sur': {
    'Marawi City': ['Marawi Poblacion', 'Basak Malutlut', 'Bangon', 'Luksadatu', 'Raya Saduc'],
    'Wao': ['Poblacion', 'Serran', 'East Gandamato', 'Manila Group'],
  },
  'Maguindanao del Norte': {
    'Cotabato City': ['Rosary Heights', 'Poblacion', 'Bagua', 'Kalanganan', 'Tamontaka'],
    'Datu Odin Sinsuat': ['Dalican', 'Awang', 'Broce', 'Capiton'],
  },
  'Maguindanao del Sur': {
    'Buluan': ['Poblacion', 'Masipag', 'Digal', 'Siling'],
    'Tacurong vicinity': ['Buenaflor', 'New Isabela', 'Poblacion'],
  },
  'Misamis Occidental': {
    'Ozamiz City': ['Gango', 'Tinago', 'Catadman', 'Poblacion', 'Bacolod'],
    'Oroquieta City': ['Poblacion', 'Mobod', 'Talairon', 'Villaflor'],
  },
  'Misamis Oriental': {
    'Cagayan de Oro City': ['Carmen', 'Kauswagan', 'Nazareth', 'Lapasan', 'Gusa'],
    'Gingoog City': ['Poblacion', 'Anakan', 'Punong', 'Lunao'],
  },
  'Sarangani': {
    'Alabel': ['Poblacion', 'Kawas', 'Ladol', 'Maribulan'],
    'Glans': ['Poblacion', 'Taluya', 'Kapatan', 'Pangyan'],
  },
  'South Cotabato': {
    'General Santos City': ['Lagao', 'Calumpang', 'Dadiangas East', 'San Isidro', 'City Heights'],
    'Koronadal City': ['Poblacion', 'Zona III', 'Concepcion', 'Avanceña'],
  },
  'Sultan Kudarat': {
    'Tacurong City': ['Poblacion', 'Buenaflor', 'Griño', 'San Pablo'],
    'Isulan': ['Poblacion', 'Kalawag I', 'Kalawag II', 'Mapantig'],
  },
  'Sulu': {
    'Jolo': ['Walled City', 'Bus-Bus', 'Chinese Pier', 'San Raymundo'],
    'Maimbung': ['Poblacion', 'Lapa', 'Lunggang', 'Bualo'],
  },
  'Surigao del Norte': {
    'Surigao City': ['Taft', 'San Juan', 'Washington', 'Luna', 'Sabang'],
    'Siargao': ['General Luna', 'Poblacion', 'Catangnan', 'Dapa'],
  },
  'Surigao del Sur': {
    'Tandag City': ['Bag-ong Lungsod', 'Mabua', 'Telaje', 'Dagocdoc', 'San Agustin'],
    'Bislig City': ['Mangagoy', 'Poblacion', 'Tabon', 'San Jose'],
  },
  'Tawi-Tawi': {
    'Bongao': ['Poblacion', 'Tubig-Bayan', 'Pag-asa', 'Sanga-Sanga', 'Simandagit'],
    'Sitangkai': ['Poblacion', 'Datu Tumanggong', 'Tongusong'],
  },
  'Zamboanga del Norte': {
    'Dipolog City': ['Barra', 'Biasong', 'Galas', 'Estaka', 'Turno'],
    'Dapitan City': ['Poblacion', 'Dawo', 'Larayan', 'Sulangon'],
  },
  'Zamboanga del Sur': {
    'Pagadian City': ['Tuburan', 'San Francisco', 'Lumbia', 'Dao', 'Balangasan'],
    'Zamboanga City': ['Pasonanca', 'Tetuan', 'Santa Maria', 'Guiwan', 'Tumaga'],
  },
  'Zamboanga Sibugay': {
    'Ipil': ['Poblacion', 'Sanito', 'Tiayon', 'Don Andres', 'Tenan'],
    'Kabasalan': ['Poblacion', 'F.L. Peña', 'Salipyasin'],
  },
};
