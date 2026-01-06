;; WasteNet: IoT Waste Management System
;; A smart contract for tracking waste disposal efficiency in smart cities

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-bin-full (err u105))
(define-constant err-insufficient-balance (err u106))
(define-constant err-invalid-status (err u107))

;; Waste bin types
(define-constant bin-type-general u1)
(define-constant bin-type-recycling u2)
(define-constant bin-type-organic u3)
(define-constant bin-type-hazardous u4)

;; Bin status codes
(define-constant status-active u1)
(define-constant status-full u2)
(define-constant status-maintenance u3)
(define-constant status-offline u4)

;; Reward constants
(define-constant reward-per-disposal u10)
(define-constant reward-recycling-bonus u5)
(define-constant reward-organic-bonus u3)

;; Data Variables
(define-data-var bin-counter uint u0)
(define-data-var disposal-counter uint u0)
(define-data-var collection-counter uint u0)
(define-data-var total-waste-collected uint u0)
(define-data-var total-rewards-distributed uint u0)

;; Data Maps

;; Waste bin registry
(define-map waste-bins
  { bin-id: uint }
  {
    location-lat: int,
    location-lon: int,
    capacity: uint,
    current-fill: uint,
    bin-type: uint,
    status: uint,
    zone-id: uint,
    installed-height: uint,
    last-collection: uint,
    total-disposals: uint,
    total-weight: uint,
    registered-by: principal
  }
)

;; Disposal event records
(define-map disposal-events
  { disposal-id: uint }
  {
    bin-id: uint,
    user: principal,
    timestamp: uint,
    weight: uint,
    bin-type: uint,
    verified: bool,
    reward-amount: uint
  }
)

;; Collection event records
(define-map collection-events
  { collection-id: uint }
  {
    route-id: uint,
    operator: principal,
    timestamp: uint,
    bins-serviced: uint,
    total-weight-collected: uint,
    duration-minutes: uint,
    zone-id: uint
  }
)

;; User statistics and profiles
(define-map user-profiles
  { user: principal }
  {
    total-disposals: uint,
    total-weight: uint,
    rewards-earned: uint,
    rewards-claimed: uint,
    compliance-score: uint,
    last-disposal: uint,
    recycling-count: uint,
    organic-count: uint
  }
)

;; Zone analytics
(define-map zone-statistics
  { zone-id: uint }
  {
    total-bins: uint,
    active-bins: uint,
    total-disposals: uint,
    total-weight: uint,
    collection-frequency: uint,
    last-collection: uint,
    overflow-incidents: uint
  }
)

;; Bin disposal history mapping
(define-map bin-disposal-count
  { bin-id: uint, disposal-index: uint }
  { disposal-id: uint }
)

;; Authorized operators
(define-map authorized-operators
  { operator: principal }
  { authorized: bool, zone-id: uint }
)

;; Collection routes
(define-map collection-routes
  { route-id: uint }
  {
    zone-id: uint,
    bin-count: uint,
    estimated-duration: uint,
    active: bool
  }
)

;; Private Functions

(define-private (calculate-reward (bin-type-id uint) (weight uint))
  (let
    (
      (base-reward reward-per-disposal)
      (bonus (if (is-eq bin-type-id bin-type-recycling)
                 reward-recycling-bonus
                 (if (is-eq bin-type-id bin-type-organic)
                     reward-organic-bonus
                     u0)))
    )
    (+ base-reward bonus)
  )
)

(define-private (update-user-profile-internal (user principal) (weight uint) (bin-type-id uint) (reward uint) (current-height uint))
  (let
    (
      (profile (default-to
        {
          total-disposals: u0,
          total-weight: u0,
          rewards-earned: u0,
          rewards-claimed: u0,
          compliance-score: u100,
          last-disposal: u0,
          recycling-count: u0,
          organic-count: u0
        }
        (map-get? user-profiles { user: user })))
    )
    (map-set user-profiles
      { user: user }
      {
        total-disposals: (+ (get total-disposals profile) u1),
        total-weight: (+ (get total-weight profile) weight),
        rewards-earned: (+ (get rewards-earned profile) reward),
        rewards-claimed: (get rewards-claimed profile),
        compliance-score: (get compliance-score profile),
        last-disposal: current-height,
        recycling-count: (if (is-eq bin-type-id bin-type-recycling)
                           (+ (get recycling-count profile) u1)
                           (get recycling-count profile)),
        organic-count: (if (is-eq bin-type-id bin-type-organic)
                         (+ (get organic-count profile) u1)
                         (get organic-count profile))
      }
    )
  )
)

(define-private (update-zone-stats (zone-id uint) (weight uint))
  (let
    (
      (stats (default-to
        {
          total-bins: u0,
          active-bins: u0,
          total-disposals: u0,
          total-weight: u0,
          collection-frequency: u0,
          last-collection: u0,
          overflow-incidents: u0
        }
        (map-get? zone-statistics { zone-id: zone-id })))
    )
    (map-set zone-statistics
      { zone-id: zone-id }
      {
        total-bins: (get total-bins stats),
        active-bins: (get active-bins stats),
        total-disposals: (+ (get total-disposals stats) u1),
        total-weight: (+ (get total-weight stats) weight),
        collection-frequency: (get collection-frequency stats),
        last-collection: (get last-collection stats),
        overflow-incidents: (get overflow-incidents stats)
      }
    )
  )
)

;; Public Functions

;; Register a new waste bin
(define-public (register-waste-bin (location-lat int) (location-lon int) (capacity uint) (bin-type-id uint) (zone-id uint))
  (let
    (
      (new-bin-id (+ (var-get bin-counter) u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) 
                  (default-to false (get authorized (map-get? authorized-operators { operator: tx-sender }))))
              err-unauthorized)
    (asserts! (and (> capacity u0) (<= bin-type-id bin-type-hazardous)) err-invalid-input)
    
    (map-set waste-bins
      { bin-id: new-bin-id }
      {
        location-lat: location-lat,
        location-lon: location-lon,
        capacity: capacity,
        current-fill: u0,
        bin-type: bin-type-id,
        status: status-active,
        zone-id: zone-id,
        installed-height: stacks-block-height,
        last-collection: stacks-block-height,
        total-disposals: u0,
        total-weight: u0,
        registered-by: tx-sender
      }
    )
    
    (var-set bin-counter new-bin-id)
    
    ;; Update zone statistics
    (let
      (
        (zone-stats (default-to
          {
            total-bins: u0,
            active-bins: u0,
            total-disposals: u0,
            total-weight: u0,
            collection-frequency: u0,
            last-collection: u0,
            overflow-incidents: u0
          }
          (map-get? zone-statistics { zone-id: zone-id })))
      )
      (map-set zone-statistics
        { zone-id: zone-id }
        {
          total-bins: (+ (get total-bins zone-stats) u1),
          active-bins: (+ (get active-bins zone-stats) u1),
          total-disposals: (get total-disposals zone-stats),
          total-weight: (get total-weight zone-stats),
          collection-frequency: (get collection-frequency zone-stats),
          last-collection: (get last-collection zone-stats),
          overflow-incidents: (get overflow-incidents zone-stats)
        }
      )
    )
    
    (ok new-bin-id)
  )
)

;; Record a disposal event
(define-public (record-disposal (bin-id uint) (weight uint))
  (let
    (
      (bin (unwrap! (map-get? waste-bins { bin-id: bin-id }) err-not-found))
      (new-disposal-id (+ (var-get disposal-counter) u1))
      (new-fill-level (+ (get current-fill bin) weight))
      (reward (calculate-reward (get bin-type bin) weight))
    )
    (asserts! (is-eq (get status bin) status-active) err-invalid-status)
    (asserts! (> weight u0) err-invalid-input)
    (asserts! (<= new-fill-level (get capacity bin)) err-bin-full)
    
    ;; Record disposal event
    (map-set disposal-events
      { disposal-id: new-disposal-id }
      {
        bin-id: bin-id,
        user: tx-sender,
        timestamp: stacks-block-height,
        weight: weight,
        bin-type: (get bin-type bin),
        verified: true,
        reward-amount: reward
      }
    )
    
    ;; Update bin data
    (map-set waste-bins
      { bin-id: bin-id }
      (merge bin {
        current-fill: new-fill-level,
        total-disposals: (+ (get total-disposals bin) u1),
        total-weight: (+ (get total-weight bin) weight),
        status: (if (>= new-fill-level (/ (* (get capacity bin) u9) u10)) status-full (get status bin))
      })
    )
    
    ;; Store disposal in bin history
    (map-set bin-disposal-count
      { bin-id: bin-id, disposal-index: (get total-disposals bin) }
      { disposal-id: new-disposal-id }
    )
    
    ;; Update counters
    (var-set disposal-counter new-disposal-id)
    (var-set total-waste-collected (+ (var-get total-waste-collected) weight))
    
    ;; Update user profile
    (update-user-profile-internal tx-sender weight (get bin-type bin) reward stacks-block-height)
    
    ;; Update zone statistics
    (update-zone-stats (get zone-id bin) weight)
    
    (ok new-disposal-id)
  )
)

;; Record a collection event
(define-public (record-collection (route-id uint) (bins-serviced-list (list 20 uint)) (total-weight uint) (duration uint))
  (let
    (
      (new-collection-id (+ (var-get collection-counter) u1))
      (bins-count (len bins-serviced-list))
    )
    (asserts! (default-to false (get authorized (map-get? authorized-operators { operator: tx-sender }))) err-unauthorized)
    (asserts! (> bins-count u0) err-invalid-input)
    
    ;; Get zone-id from first bin in list
    (let
      (
        (first-bin-id (unwrap! (element-at bins-serviced-list u0) err-invalid-input))
        (first-bin (unwrap! (map-get? waste-bins { bin-id: first-bin-id }) err-not-found))
        (zone-id (get zone-id first-bin))
      )
      
      ;; Record collection event
      (map-set collection-events
        { collection-id: new-collection-id }
        {
          route-id: route-id,
          operator: tx-sender,
          timestamp: stacks-block-height,
          bins-serviced: bins-count,
          total-weight-collected: total-weight,
          duration-minutes: duration,
          zone-id: zone-id
        }
      )
      
      (var-set collection-counter new-collection-id)
      
      ;; Update zone last collection
      (let
        (
          (zone-stats (unwrap! (map-get? zone-statistics { zone-id: zone-id }) err-not-found))
        )
        (map-set zone-statistics
          { zone-id: zone-id }
          (merge zone-stats { last-collection: stacks-block-height })
        )
      )
      
      (ok new-collection-id)
    )
  )
)

;; Update bin status and fill level
(define-public (update-bin-status (bin-id uint) (new-fill uint) (new-status uint))
  (let
    (
      (bin (unwrap! (map-get? waste-bins { bin-id: bin-id }) err-not-found))
    )
    (asserts! (default-to false (get authorized (map-get? authorized-operators { operator: tx-sender }))) err-unauthorized)
    (asserts! (<= new-fill (get capacity bin)) err-invalid-input)
    (asserts! (<= new-status status-offline) err-invalid-status)
    
    (map-set waste-bins
      { bin-id: bin-id }
      (merge bin {
        current-fill: new-fill,
        status: new-status
      })
    )
    
    (ok true)
  )
)

;; Empty a bin (reset fill level)
(define-public (empty-bin (bin-id uint))
  (let
    (
      (bin (unwrap! (map-get? waste-bins { bin-id: bin-id }) err-not-found))
    )
    (asserts! (default-to false (get authorized (map-get? authorized-operators { operator: tx-sender }))) err-unauthorized)
    
    (map-set waste-bins
      { bin-id: bin-id }
      (merge bin {
        current-fill: u0,
        status: status-active,
        last-collection: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Update bin location
(define-public (update-bin-location (bin-id uint) (new-lat int) (new-lon int))
  (let
    (
      (bin (unwrap! (map-get? waste-bins { bin-id: bin-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner)
                  (default-to false (get authorized (map-get? authorized-operators { operator: tx-sender }))))
              err-unauthorized)
    
    (map-set waste-bins
      { bin-id: bin-id }
      (merge bin {
        location-lat: new-lat,
        location-lon: new-lon
      })
    )
    
    (ok true)
  )
)

;; Claim rewards
(define-public (claim-rewards)
  (let
    (
      (profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
      (unclaimed (- (get rewards-earned profile) (get rewards-claimed profile)))
    )
    (asserts! (> unclaimed u0) err-insufficient-balance)
    
    (map-set user-profiles
      { user: tx-sender }
      (merge profile { rewards-claimed: (get rewards-earned profile) })
    )
    
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) unclaimed))
    
    (ok unclaimed)
  )
)

;; Authorize operator
(define-public (authorize-operator (operator principal) (zone-id uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-operators
      { operator: operator }
      { authorized: true, zone-id: zone-id }
    )
    
    (ok true)
  )
)

;; Revoke operator authorization
(define-public (revoke-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-operators
      { operator: operator }
      { authorized: false, zone-id: u0 }
    )
    
    (ok true)
  )
)

;; Create collection route
(define-public (create-collection-route (route-id uint) (zone-id uint) (bin-count uint) (estimated-duration uint))
  (begin
    (asserts! (or (is-eq tx-sender contract-owner)
                  (default-to false (get authorized (map-get? authorized-operators { operator: tx-sender }))))
              err-unauthorized)
    (asserts! (is-none (map-get? collection-routes { route-id: route-id })) err-already-exists)
    
    (map-set collection-routes
      { route-id: route-id }
      {
        zone-id: zone-id,
        bin-count: bin-count,
        estimated-duration: estimated-duration,
        active: true
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get bin information
(define-read-only (get-bin-info (bin-id uint))
  (map-get? waste-bins { bin-id: bin-id })
)

;; Get disposal event
(define-read-only (get-disposal-event (disposal-id uint))
  (map-get? disposal-events { disposal-id: disposal-id })
)

;; Get collection event
(define-read-only (get-collection-event (collection-id uint))
  (map-get? collection-events { collection-id: collection-id })
)

;; Get user profile
(define-read-only (get-user-stats (user principal))
  (map-get? user-profiles { user: user })
)

;; Get zone statistics
(define-read-only (get-zone-metrics (zone-id uint))
  (map-get? zone-statistics { zone-id: zone-id })
)

;; Get bin fill percentage
(define-read-only (get-bin-fill-percentage (bin-id uint))
  (match (map-get? waste-bins { bin-id: bin-id })
    bin (ok (/ (* (get current-fill bin) u100) (get capacity bin)))
    err-not-found
  )
)

;; Calculate potential reward for disposal
(define-read-only (calculate-disposal-reward (bin-id uint) (weight uint))
  (match (map-get? waste-bins { bin-id: bin-id })
    bin (ok (calculate-reward (get bin-type bin) weight))
    err-not-found
  )
)

;; Get unclaimed rewards for user
(define-read-only (get-unclaimed-rewards (user principal))
  (match (map-get? user-profiles { user: user })
    profile (ok (- (get rewards-earned profile) (get rewards-claimed profile)))
    (ok u0)
  )
)

;; Check if operator is authorized
(define-read-only (is-authorized-operator (operator principal))
  (default-to false (get authorized (map-get? authorized-operators { operator: operator })))
)

;; Get collection route info
(define-read-only (get-route-info (route-id uint))
  (map-get? collection-routes { route-id: route-id })
)

;; Get total system statistics
(define-read-only (get-system-stats)
  (ok {
    total-bins: (var-get bin-counter),
    total-disposals: (var-get disposal-counter),
    total-collections: (var-get collection-counter),
    total-waste-collected: (var-get total-waste-collected),
    total-rewards-distributed: (var-get total-rewards-distributed)
  })
)

;; Get bin disposal history entry
(define-read-only (get-bin-disposal-at-index (bin-id uint) (index uint))
  (map-get? bin-disposal-count { bin-id: bin-id, disposal-index: index })
)

;; Check if bin needs collection
(define-read-only (needs-collection (bin-id uint))
  (match (map-get? waste-bins { bin-id: bin-id })
    bin (ok (or 
              (is-eq (get status bin) status-full)
              (>= (get current-fill bin) (/ (* (get capacity bin) u8) u10))))
    err-not-found
  )
)

;; title: wastenet-core
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

