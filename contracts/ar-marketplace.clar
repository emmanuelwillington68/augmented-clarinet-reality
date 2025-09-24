;; AR Marketplace Smart Contract
;; Facilitates trading, renting, and monetizing AR objects

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_ALREADY_EXISTS (err u202))
(define-constant ERR_INVALID_PRICE (err u203))
(define-constant ERR_INSUFFICIENT_FUNDS (err u204))
(define-constant ERR_LISTING_EXPIRED (err u205))
(define-constant ERR_SELF_PURCHASE (err u206))
(define-constant ERR_RENTAL_ACTIVE (err u207))
(define-constant ERR_INVALID_DURATION (err u208))

;; Data Variables
(define-data-var next-listing-id uint u1)
(define-data-var next-rental-id uint u1)
(define-data-var marketplace-fee uint u250) ;; 2.5% fee in basis points
(define-data-var total-sales uint u0)
(define-data-var total-volume uint u0)

;; Maps
(define-map marketplace-listings
  uint ;; listing-id
  {
    object-id: uint,
    seller: principal,
    price: uint,
    currency: (string-ascii 10),
    listing-type: (string-ascii 20), ;; "sale" or "rental"
    created-at: uint,
    expires-at: uint,
    is-active: bool,
    rental-duration: (optional uint),
    rental-price-per-day: (optional uint)
  }
)

(define-map active-rentals
  uint ;; rental-id
  {
    object-id: uint,
    listing-id: uint,
    renter: principal,
    owner: principal,
    start-date: uint,
    end-date: uint,
    daily-rate: uint,
    total-paid: uint,
    is-active: bool
  }
)

(define-map object-listings
  uint ;; object-id
  (list 50 uint) ;; listing-ids
)

(define-map user-listings
  principal
  (list 100 uint) ;; listing-ids
)

(define-map user-rentals
  principal
  (list 50 uint) ;; rental-ids
)

(define-map sale-history
  uint ;; object-id
  {
    last-sale-price: uint,
    last-sale-date: uint,
    total-sales: uint,
    highest-sale: uint
  }
)

(define-map user-ratings
  principal
  {
    total-rating: uint,
    rating-count: uint,
    average-rating: uint
  }
)

;; Helper Functions
(define-private (calculate-marketplace-fee (amount uint))
  (/ (* amount (var-get marketplace-fee)) u10000)
)

(define-private (is-listing-valid (listing-id uint))
  (match (map-get? marketplace-listings listing-id)
    listing-data (and 
      (get is-active listing-data)
      (<= stacks-block-height (get expires-at listing-data))
    )
    false
  )
)

(define-private (add-to-object-listings (object-id uint) (listing-id uint))
  (let ((current-list (default-to (list) (map-get? object-listings object-id))))
    (map-set object-listings object-id 
      (unwrap-panic (as-max-len? (append current-list listing-id) u50))
    )
  )
)

(define-private (add-to-user-listings (user principal) (listing-id uint))
  (let ((current-list (default-to (list) (map-get? user-listings user))))
    (map-set user-listings user 
      (unwrap-panic (as-max-len? (append current-list listing-id) u100))
    )
  )
)

(define-private (add-to-user-rentals (user principal) (rental-id uint))
  (let ((current-list (default-to (list) (map-get? user-rentals user))))
    (map-set user-rentals user 
      (unwrap-panic (as-max-len? (append current-list rental-id) u50))
    )
  )
)

(define-private (update-sale-history (object-id uint) (sale-price uint))
  (let (
    (current-history (default-to 
      { last-sale-price: u0, last-sale-date: u0, total-sales: u0, highest-sale: u0 }
      (map-get? sale-history object-id)
    ))
  )
    (map-set sale-history object-id {
      last-sale-price: sale-price,
      last-sale-date: stacks-block-height,
      total-sales: (+ (get total-sales current-history) u1),
      highest-sale: (if (> sale-price (get highest-sale current-history)) 
        sale-price 
        (get highest-sale current-history)
      )
    })
  )
)

;; Public Functions

;; Create a marketplace listing for sale
(define-public (create-sale-listing 
  (object-id uint)
  (price uint)
  (currency (string-ascii 10))
  (duration-blocks uint)
)
  (let (
    (listing-id (var-get next-listing-id))
    (expires-at (+ stacks-block-height duration-blocks))
  )
    (asserts! (> price u0) ERR_INVALID_PRICE)
    (asserts! (> duration-blocks u0) ERR_INVALID_DURATION)
    
    ;; Create the listing
    (map-set marketplace-listings listing-id {
      object-id: object-id,
      seller: tx-sender,
      price: price,
      currency: currency,
      listing-type: "sale",
      created-at: stacks-block-height,
      expires-at: expires-at,
      is-active: true,
      rental-duration: none,
      rental-price-per-day: none
    })
    
    ;; Update indexes
    (add-to-object-listings object-id listing-id)
    (add-to-user-listings tx-sender listing-id)
    
    ;; Update counter
    (var-set next-listing-id (+ listing-id u1))
    
    (ok listing-id)
  )
)

;; Create a marketplace listing for rental
(define-public (create-rental-listing 
  (object-id uint)
  (daily-rate uint)
  (currency (string-ascii 10))
  (max-rental-days uint)
  (duration-blocks uint)
)
  (let (
    (listing-id (var-get next-listing-id))
    (expires-at (+ stacks-block-height duration-blocks))
  )
    (asserts! (> daily-rate u0) ERR_INVALID_PRICE)
    (asserts! (> max-rental-days u0) ERR_INVALID_DURATION)
    (asserts! (> duration-blocks u0) ERR_INVALID_DURATION)
    
    ;; Create the listing
    (map-set marketplace-listings listing-id {
      object-id: object-id,
      seller: tx-sender,
      price: daily-rate,
      currency: currency,
      listing-type: "rental",
      created-at: stacks-block-height,
      expires-at: expires-at,
      is-active: true,
      rental-duration: (some max-rental-days),
      rental-price-per-day: (some daily-rate)
    })
    
    ;; Update indexes
    (add-to-object-listings object-id listing-id)
    (add-to-user-listings tx-sender listing-id)
    
    ;; Update counter
    (var-set next-listing-id (+ listing-id u1))
    
    (ok listing-id)
  )
)

;; Purchase an AR object
(define-public (purchase-object (listing-id uint))
  (let (
    (listing-data (unwrap! (map-get? marketplace-listings listing-id) ERR_NOT_FOUND))
    (object-id (get object-id listing-data))
    (seller (get seller listing-data))
    (price (get price listing-data))
    (marketplace-fee-amount (calculate-marketplace-fee price))
    (seller-amount (- price marketplace-fee-amount))
  )
    ;; Validations
    (asserts! (is-listing-valid listing-id) ERR_LISTING_EXPIRED)
    (asserts! (is-eq (get listing-type listing-data) "sale") ERR_UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender seller)) ERR_SELF_PURCHASE)
    
    ;; Process payment
    (try! (stx-transfer? seller-amount tx-sender seller))
    (try! (stx-transfer? marketplace-fee-amount tx-sender CONTRACT_OWNER))
    
    ;; Deactivate listing
    (map-set marketplace-listings listing-id 
      (merge listing-data { is-active: false })
    )
    
    ;; Update sale history and statistics
    (update-sale-history object-id price)
    (var-set total-sales (+ (var-get total-sales) u1))
    (var-set total-volume (+ (var-get total-volume) price))
    
    (ok { 
      object-id: object-id, 
      seller: seller, 
      buyer: tx-sender, 
      price: price,
      fee: marketplace-fee-amount
    })
  )
)

;; Rent an AR object
(define-public (rent-object (listing-id uint) (rental-days uint))
  (let (
    (listing-data (unwrap! (map-get? marketplace-listings listing-id) ERR_NOT_FOUND))
    (object-id (get object-id listing-data))
    (owner (get seller listing-data))
    (daily-rate (unwrap! (get rental-price-per-day listing-data) ERR_UNAUTHORIZED))
    (max-days (unwrap! (get rental-duration listing-data) ERR_UNAUTHORIZED))
    (total-cost (* daily-rate rental-days))
    (marketplace-fee-amount (calculate-marketplace-fee total-cost))
    (owner-amount (- total-cost marketplace-fee-amount))
    (rental-id (var-get next-rental-id))
    (end-date (+ stacks-block-height (* rental-days u144))) ;; Assuming ~144 blocks per day
  )
    ;; Validations
    (asserts! (is-listing-valid listing-id) ERR_LISTING_EXPIRED)
    (asserts! (is-eq (get listing-type listing-data) "rental") ERR_UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender owner)) ERR_SELF_PURCHASE)
    (asserts! (<= rental-days max-days) ERR_INVALID_DURATION)
    (asserts! (> rental-days u0) ERR_INVALID_DURATION)
    
    ;; Process payment
    (try! (stx-transfer? owner-amount tx-sender owner))
    (try! (stx-transfer? marketplace-fee-amount tx-sender CONTRACT_OWNER))
    
    ;; Create rental record
    (map-set active-rentals rental-id {
      object-id: object-id,
      listing-id: listing-id,
      renter: tx-sender,
      owner: owner,
      start-date: stacks-block-height,
      end-date: end-date,
      daily-rate: daily-rate,
      total-paid: total-cost,
      is-active: true
    })
    
    ;; Update indexes
    (add-to-user-rentals tx-sender rental-id)
    (add-to-user-rentals owner rental-id)
    
    ;; Update counter
    (var-set next-rental-id (+ rental-id u1))
    
    (ok rental-id)
  )
)

;; Cancel a listing
(define-public (cancel-listing (listing-id uint))
  (let ((listing-data (unwrap! (map-get? marketplace-listings listing-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get seller listing-data)) ERR_UNAUTHORIZED)
    (asserts! (get is-active listing-data) ERR_NOT_FOUND)
    
    (map-set marketplace-listings listing-id 
      (merge listing-data { is-active: false })
    )
    
    (ok true)
  )
)

;; End a rental early (by renter or owner)
(define-public (end-rental (rental-id uint))
  (let ((rental-data (unwrap! (map-get? active-rentals rental-id) ERR_NOT_FOUND)))
    (asserts! (or 
      (is-eq tx-sender (get renter rental-data))
      (is-eq tx-sender (get owner rental-data))
    ) ERR_UNAUTHORIZED)
    (asserts! (get is-active rental-data) ERR_NOT_FOUND)
    
    (map-set active-rentals rental-id 
      (merge rental-data { is-active: false })
    )
    
    (ok true)
  )
)

;; Rate a user after transaction
(define-public (rate-user (user principal) (rating uint))
  (let (
    (current-rating (default-to 
      { total-rating: u0, rating-count: u0, average-rating: u0 }
      (map-get? user-ratings user)
    ))
    (new-total (+ (get total-rating current-rating) rating))
    (new-count (+ (get rating-count current-rating) u1))
    (new-average (/ new-total new-count))
  )
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_PRICE)
    
    (map-set user-ratings user {
      total-rating: new-total,
      rating-count: new-count,
      average-rating: new-average
    })
    
    (ok new-average)
  )
)

;; Read-only Functions

;; Get listing details
(define-read-only (get-listing (listing-id uint))
  (map-get? marketplace-listings listing-id)
)

;; Get rental details
(define-read-only (get-rental (rental-id uint))
  (map-get? active-rentals rental-id)
)

;; Get listings for an object
(define-read-only (get-object-listings (object-id uint))
  (default-to (list) (map-get? object-listings object-id))
)

;; Get user's listings
(define-read-only (get-user-listings (user principal))
  (default-to (list) (map-get? user-listings user))
)

;; Get user's rentals
(define-read-only (get-user-rentals (user principal))
  (default-to (list) (map-get? user-rentals user))
)

;; Get sale history for an object
(define-read-only (get-sale-history (object-id uint))
  (map-get? sale-history object-id)
)

;; Get user rating
(define-read-only (get-user-rating (user principal))
  (map-get? user-ratings user)
)

;; Get marketplace statistics
(define-read-only (get-marketplace-stats)
  {
    total-sales: (var-get total-sales),
    total-volume: (var-get total-volume),
    marketplace-fee: (var-get marketplace-fee)
  }
)

;; Admin Functions

;; Update marketplace fee (admin only)
(define-public (set-marketplace-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-fee u1000) ERR_INVALID_PRICE) ;; Max 10%
    (var-set marketplace-fee new-fee)
    (ok true)
  )
)


;; title: ar-marketplace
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

