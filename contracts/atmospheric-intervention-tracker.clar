;; atmospheric-intervention-tracker
;; Monitor solar radiation management and carbon capture geoengineering projects
;; Track project status, location, and implementation progress

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-project-not-found (err u101))
(define-constant err-invalid-status (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-coordinates (err u104))

;; Project status constants
(define-constant status-proposed u0)
(define-constant status-approved u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-suspended u4)

;; data maps and vars
(define-data-var project-counter uint u0)
(define-data-var total-carbon-captured uint u0)
(define-data-var total-projects uint u0)

;; Project data structure
(define-map projects
  { project-id: uint }
  {
    name: (string-ascii 100),
    project-type: (string-ascii 50),
    location: { latitude: int, longitude: int },
    status: uint,
    start-date: uint,
    end-date: (optional uint),
    carbon-target: uint,
    carbon-captured: uint,
    manager: principal,
    funding-required: uint,
    created-at: uint
  }
)

;; Project managers authorization
(define-map authorized-managers
  { manager: principal }
  { authorized: bool }
)

;; Location-based project tracking
(define-map location-projects
  { latitude: int, longitude: int }
  { project-count: uint }
)

;; Monthly progress tracking
(define-map monthly-progress
  { project-id: uint, month: uint, year: uint }
  { carbon-captured: uint, progress-percentage: uint, notes: (string-ascii 500) }
)

;; private functions
(define-private (is-valid-status (status uint))
  (or 
    (is-eq status status-proposed)
    (is-eq status status-approved)
    (is-eq status status-in-progress)
    (is-eq status status-completed)
    (is-eq status status-suspended)
  )
)

(define-private (is-valid-coordinates (latitude int) (longitude int))
  (and 
    (>= latitude -900000)
    (<= latitude 900000)
    (>= longitude -1800000)
    (<= longitude 1800000)
  )
)

(define-private (is-authorized-manager (manager principal))
  (default-to false (get authorized (map-get? authorized-managers { manager: manager })))
)

;; public functions

;; Add authorized project manager
(define-public (add-authorized-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-managers { manager: manager } { authorized: true }))
  )
)

;; Remove authorized project manager
(define-public (remove-authorized-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-managers { manager: manager } { authorized: false }))
  )
)

;; Create new intervention project
(define-public (create-project 
    (name (string-ascii 100))
    (project-type (string-ascii 50))
    (latitude int)
    (longitude int)
    (carbon-target uint)
    (funding-required uint)
  )
  (let (
    (project-id (+ (var-get project-counter) u1))
    (current-time u1000000)
  )
    (asserts! (or (is-eq tx-sender contract-owner) (is-authorized-manager tx-sender)) err-unauthorized)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-coordinates)
    (asserts! (> carbon-target u0) (err u105))
    (asserts! (> funding-required u0) (err u106))
    
    (map-set projects
      { project-id: project-id }
      {
        name: name,
        project-type: project-type,
        location: { latitude: latitude, longitude: longitude },
        status: status-proposed,
        start-date: current-time,
        end-date: none,
        carbon-target: carbon-target,
        carbon-captured: u0,
        manager: tx-sender,
        funding-required: funding-required,
        created-at: current-time
      }
    )
    
    ;; Update location tracking
    (map-set location-projects
      { latitude: latitude, longitude: longitude }
      { project-count: (+ (default-to u0 (get project-count (map-get? location-projects { latitude: latitude, longitude: longitude }))) u1) }
    )
    
    (var-set project-counter project-id)
    (var-set total-projects (+ (var-get total-projects) u1))
    (ok project-id)
  )
)

;; Update project status
(define-public (update-project-status (project-id uint) (new-status uint))
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
  )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get manager project))) err-unauthorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (ok (map-set projects
      { project-id: project-id }
      (merge project { status: new-status })
    ))
  )
)

;; Record monthly progress
(define-public (record-monthly-progress 
    (project-id uint) 
    (month uint) 
    (year uint)
    (carbon-captured uint)
    (progress-percentage uint)
    (notes (string-ascii 500))
  )
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
  )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get manager project))) err-unauthorized)
    (asserts! (<= month u12) (err u107))
    (asserts! (>= year u2023) (err u108))
    (asserts! (<= progress-percentage u100) (err u109))
    
    (ok (map-set monthly-progress
      { project-id: project-id, month: month, year: year }
      { carbon-captured: carbon-captured, progress-percentage: progress-percentage, notes: notes }
    ))
  )
)

;; Update total carbon captured for project
(define-public (update-carbon-captured (project-id uint) (new-carbon-captured uint))
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
    (current-captured (get carbon-captured project))
    (difference (- new-carbon-captured current-captured))
  )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get manager project))) err-unauthorized)
    (asserts! (<= new-carbon-captured (get carbon-target project)) (err u110))
    
    (map-set projects
      { project-id: project-id }
      (merge project { carbon-captured: new-carbon-captured })
    )
    
    (var-set total-carbon-captured (+ (var-get total-carbon-captured) difference))
    (ok true)
  )
)

;; Complete project
(define-public (complete-project (project-id uint))
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
    (current-time u1000000)
  )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get manager project))) err-unauthorized)
    (asserts! (is-eq (get status project) status-in-progress) (err u111))
    
    (ok (map-set projects
      { project-id: project-id }
      (merge project { 
        status: status-completed,
        end-date: (some current-time)
      })
    ))
  )
)

;; Read-only functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get monthly progress
(define-read-only (get-monthly-progress (project-id uint) (month uint) (year uint))
  (map-get? monthly-progress { project-id: project-id, month: month, year: year })
)

;; Get project counter
(define-read-only (get-project-counter)
  (var-get project-counter)
)

;; Get total carbon captured
(define-read-only (get-total-carbon-captured)
  (var-get total-carbon-captured)
)

;; Get total projects
(define-read-only (get-total-projects)
  (var-get total-projects)
)

;; Get location project count
(define-read-only (get-location-project-count (latitude int) (longitude int))
  (default-to u0 (get project-count (map-get? location-projects { latitude: latitude, longitude: longitude })))
)

;; Check if manager is authorized
(define-read-only (is-manager-authorized (manager principal))
  (is-authorized-manager manager)
)

