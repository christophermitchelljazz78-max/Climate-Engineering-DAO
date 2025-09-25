;; climate-impact-oracle
;; Real-time measurement of global temperature and atmospheric composition changes
;; Provide verified environmental measurements and track effectiveness of intervention projects

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-data (err u202))
(define-constant err-measurement-not-found (err u203))
(define-constant err-invalid-timestamp (err u204))
(define-constant err-invalid-location (err u205))

;; Data source constants
(define-constant source-satellite u1)
(define-constant source-ground-station u2)
(define-constant source-iot-sensor u3)
(define-constant source-research-facility u4)

;; data vars
(define-data-var measurement-counter uint u0)
(define-data-var global-temperature uint u0) ;; stored in hundredths of degrees Celsius
(define-data-var global-co2-level uint u0) ;; stored in ppm
(define-data-var last-update-time uint u0)
(define-data-var total-measurements uint u0)

;; Oracle operators authorization
(define-map authorized-oracles
  { oracle: principal }
  { authorized: bool, data-source: uint }
)

;; Temperature measurements
(define-map temperature-measurements
  { measurement-id: uint }
  {
    location: { latitude: int, longitude: int },
    temperature: int, ;; in hundredths of degrees Celsius
    timestamp: uint,
    data-source: uint,
    oracle: principal,
    verified: bool
  }
)

;; Atmospheric composition measurements
(define-map atmospheric-measurements
  { measurement-id: uint }
  {
    location: { latitude: int, longitude: int },
    co2-level: uint, ;; in ppm
    methane-level: uint, ;; in ppb
    timestamp: uint,
    data-source: uint,
    oracle: principal,
    verified: bool
  }
)

;; Project impact tracking
(define-map project-impact-data
  { project-id: uint, measurement-date: uint }
  {
    temperature-change: int, ;; change from baseline in hundredths of degrees
    co2-change: int, ;; change from baseline in ppm
    effectiveness-score: uint, ;; 0-100 scale
    verified: bool
  }
)

;; Regional climate averages
(define-map regional-averages
  { region-id: uint, year: uint, month: uint }
  {
    avg-temperature: int,
    avg-co2-level: uint,
    measurement-count: uint,
    last-updated: uint
  }
)

;; Data verification log
(define-map verification-log
  { measurement-id: uint }
  { verified-by: principal, verification-time: uint, notes: (string-ascii 200) }
)

;; private functions
(define-private (is-authorized-oracle (oracle principal))
  (default-to false (get authorized (map-get? authorized-oracles { oracle: oracle })))
)

(define-private (is-valid-coordinates (latitude int) (longitude int))
  (and 
    (>= latitude -900000)
    (<= latitude 900000)
    (>= longitude -1800000)
    (<= longitude 1800000)
  )
)

(define-private (is-valid-temperature (temperature int))
  (and (>= temperature -10000) (<= temperature 6000)) ;; -100C to 60C
)

(define-private (is-valid-co2-level (co2-level uint))
  (and (>= co2-level u200) (<= co2-level u2000)) ;; 200-2000 ppm
)

(define-private (get-region-id (latitude int) (longitude int))
  ;; Simple region mapping: divide world into 36 regions (6x6 grid)
  (+ (* (/ (to-uint (+ latitude 900000)) u300000) u6) (/ (to-uint (+ longitude 1800000)) u600000))
)

;; public functions

;; Add authorized oracle
(define-public (add-authorized-oracle (oracle principal) (data-source uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= data-source source-research-facility) err-invalid-data)
    (ok (map-set authorized-oracles 
      { oracle: oracle } 
      { authorized: true, data-source: data-source }
    ))
  )
)

;; Remove oracle authorization
(define-public (remove-authorized-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-oracles 
      { oracle: oracle } 
      { authorized: false, data-source: u0 }
    ))
  )
)

;; Submit temperature measurement
(define-public (submit-temperature-measurement
    (latitude int)
    (longitude int)
    (temperature int)
    (timestamp uint)
  )
  (let (
    (measurement-id (+ (var-get measurement-counter) u1))
    (oracle-data (unwrap! (map-get? authorized-oracles { oracle: tx-sender }) err-unauthorized))
  )
    (asserts! (get authorized oracle-data) err-unauthorized)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-location)
    (asserts! (is-valid-temperature temperature) err-invalid-data)
    (asserts! (> timestamp u0) err-invalid-timestamp)
    
    (map-set temperature-measurements
      { measurement-id: measurement-id }
      {
        location: { latitude: latitude, longitude: longitude },
        temperature: temperature,
        timestamp: timestamp,
        data-source: (get data-source oracle-data),
        oracle: tx-sender,
        verified: false
      }
    )
    
    (var-set measurement-counter measurement-id)
    (var-set total-measurements (+ (var-get total-measurements) u1))
    (ok measurement-id)
  )
)

;; Submit atmospheric composition measurement
(define-public (submit-atmospheric-measurement
    (latitude int)
    (longitude int)
    (co2-level uint)
    (methane-level uint)
    (timestamp uint)
  )
  (let (
    (measurement-id (+ (var-get measurement-counter) u1))
    (oracle-data (unwrap! (map-get? authorized-oracles { oracle: tx-sender }) err-unauthorized))
  )
    (asserts! (get authorized oracle-data) err-unauthorized)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-location)
    (asserts! (is-valid-co2-level co2-level) err-invalid-data)
    (asserts! (> timestamp u0) err-invalid-timestamp)
    
    (map-set atmospheric-measurements
      { measurement-id: measurement-id }
      {
        location: { latitude: latitude, longitude: longitude },
        co2-level: co2-level,
        methane-level: methane-level,
        timestamp: timestamp,
        data-source: (get data-source oracle-data),
        oracle: tx-sender,
        verified: false
      }
    )
    
    (var-set measurement-counter measurement-id)
    (var-set total-measurements (+ (var-get total-measurements) u1))
    (ok measurement-id)
  )
)

;; Verify measurement data
(define-public (verify-measurement (measurement-id uint) (notes (string-ascii 200)))
  (let (
    (temp-measurement (map-get? temperature-measurements { measurement-id: measurement-id }))
    (atmo-measurement (map-get? atmospheric-measurements { measurement-id: measurement-id }))
    (current-time u1000000)
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (or (is-some temp-measurement) (is-some atmo-measurement)) err-measurement-not-found)
    
    ;; Update verification status for temperature measurement
    (match temp-measurement
      measurement (map-set temperature-measurements
        { measurement-id: measurement-id }
        (merge measurement { verified: true })
      )
      true
    )
    
    ;; Update verification status for atmospheric measurement
    (match atmo-measurement
      measurement (map-set atmospheric-measurements
        { measurement-id: measurement-id }
        (merge measurement { verified: true })
      )
      true
    )
    
    ;; Log verification
    (map-set verification-log
      { measurement-id: measurement-id }
      { verified-by: tx-sender, verification-time: current-time, notes: notes }
    )
    
    (ok true)
  )
)

;; Record project impact data
(define-public (record-project-impact
    (project-id uint)
    (measurement-date uint)
    (temperature-change int)
    (co2-change int)
    (effectiveness-score uint)
  )
  (begin
    (asserts! (is-authorized-oracle tx-sender) err-unauthorized)
    (asserts! (<= effectiveness-score u100) err-invalid-data)
    (asserts! (> measurement-date u0) err-invalid-timestamp)
    
    (ok (map-set project-impact-data
      { project-id: project-id, measurement-date: measurement-date }
      {
        temperature-change: temperature-change,
        co2-change: co2-change,
        effectiveness-score: effectiveness-score,
        verified: false
      }
    ))
  )
)

;; Update global climate metrics
(define-public (update-global-metrics (new-temperature uint) (new-co2-level uint))
  (let (
    (current-time u1000000)
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-co2-level new-co2-level) err-invalid-data)
    
    (var-set global-temperature new-temperature)
    (var-set global-co2-level new-co2-level)
    (var-set last-update-time current-time)
    (ok true)
  )
)

;; Update regional averages
(define-public (update-regional-average
    (region-id uint)
    (year uint)
    (month uint)
    (avg-temperature int)
    (avg-co2-level uint)
    (measurement-count uint)
  )
  (let (
    (current-time u1000000)
  )
    (asserts! (is-authorized-oracle tx-sender) err-unauthorized)
    (asserts! (<= month u12) err-invalid-data)
    (asserts! (>= year u2020) err-invalid-data)
    
    (ok (map-set regional-averages
      { region-id: region-id, year: year, month: month }
      {
        avg-temperature: avg-temperature,
        avg-co2-level: avg-co2-level,
        measurement-count: measurement-count,
        last-updated: current-time
      }
    ))
  )
)

;; Read-only functions

;; Get temperature measurement
(define-read-only (get-temperature-measurement (measurement-id uint))
  (map-get? temperature-measurements { measurement-id: measurement-id })
)

;; Get atmospheric measurement
(define-read-only (get-atmospheric-measurement (measurement-id uint))
  (map-get? atmospheric-measurements { measurement-id: measurement-id })
)

;; Get project impact data
(define-read-only (get-project-impact (project-id uint) (measurement-date uint))
  (map-get? project-impact-data { project-id: project-id, measurement-date: measurement-date })
)

;; Get regional average
(define-read-only (get-regional-average (region-id uint) (year uint) (month uint))
  (map-get? regional-averages { region-id: region-id, year: year, month: month })
)

;; Get global temperature
(define-read-only (get-global-temperature)
  (var-get global-temperature)
)

;; Get global CO2 level
(define-read-only (get-global-co2-level)
  (var-get global-co2-level)
)

;; Get last update time
(define-read-only (get-last-update-time)
  (var-get last-update-time)
)

;; Get measurement counter
(define-read-only (get-measurement-counter)
  (var-get measurement-counter)
)

;; Get total measurements
(define-read-only (get-total-measurements)
  (var-get total-measurements)
)

;; Check if oracle is authorized
(define-read-only (is-oracle-authorized (oracle principal))
  (is-authorized-oracle oracle)
)

;; Get verification info
(define-read-only (get-verification-info (measurement-id uint))
  (map-get? verification-log { measurement-id: measurement-id })
)

