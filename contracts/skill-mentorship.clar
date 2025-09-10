;; Skill Mentorship Matching Smart Contract
;; Blockchain-based skill mentorship matching platform

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_OWNER (err u100))
(define-constant ERR_USER_NOT_FOUND (err u101))
(define-constant ERR_INVALID_USER_TYPE (err u102))
(define-constant ERR_AGREEMENT_NOT_FOUND (err u103))
(define-constant ERR_INSUFFICIENT_BALANCE (err u104))
(define-constant ERR_INVALID_AMOUNT (err u105))
(define-constant ERR_UNAUTHORIZED (err u106))
(define-constant ERR_MILESTONE_NOT_FOUND (err u108))
(define-constant ERR_MILESTONE_COMPLETED (err u109))
(define-constant ERR_INVALID_RATING (err u110))
(define-constant ERR_CONTRACT_PAUSED (err u111))

;; Platform configuration
(define-constant PLATFORM_FEE_PERCENTAGE u1000) ;; 10% in basis points
(define-constant MIN_HOURLY_RATE u100000)        ;; 0.1 STX minimum
(define-constant MAX_HOURLY_RATE u10000000000)   ;; 10,000 STX maximum
(define-constant MIN_REPUTATION u0)
(define-constant MAX_REPUTATION u5000)           ;; 5.0 rating with 3 decimal places
(define-constant DISPUTE_VOTING_PERIOD u1008)   ;; ~7 days in blocks

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var user-counter uint u0)
(define-data-var agreement-counter uint u0)
(define-data-var milestone-counter uint u0)
(define-data-var total-platform-fees uint u0)
(define-data-var total-mentorship-value uint u0)

;; User profile data structure
(define-map user-profiles principal {
    user-id: uint,
    user-type: uint,  ;; 1 = mentor, 2 = mentee, 3 = both
    reputation-score: uint,
    total-sessions: uint,
    completed-sessions: uint,
    hourly-rate: uint,
    skills: (list 10 (string-ascii 50)),
    experience-level: uint,  ;; 1 = beginner, 2 = intermediate, 3 = advanced, 4 = expert
    is-active: bool,
    registration-time: uint
})

;; Mentorship agreements
(define-map mentorship-agreements uint {
    agreement-id: uint,
    mentor: principal,
    mentee: principal,
    total-amount: uint,
    hourly-rate: uint,
    estimated-hours: uint,
    skills-focus: (list 5 (string-ascii 50)),
    status: uint, ;; 1 = proposed, 2 = active, 3 = completed, 4 = disputed, 5 = cancelled
    start-time: uint,
    end-time: uint,
    milestones-total: uint,
    milestones-completed: uint
})

;; Milestone tracking
(define-map milestones uint {
    milestone-id: uint,
    agreement-id: uint,
    description: (string-ascii 200),
    amount: uint,
    status: uint, ;; 1 = pending, 2 = completed, 3 = disputed
    completion-time: uint,
    mentor-approved: bool,
    mentee-approved: bool
})

;; Rating and review system
(define-map session-ratings uint {
    agreement-id: uint,
    rater: principal,
    rated-user: principal,
    rating: uint, ;; 1000 = 1.0, 5000 = 5.0
    review: (string-ascii 500),
    timestamp: uint
})

;; Escrow balances for agreements
(define-map agreement-escrow uint uint)

;; User matching preferences
(define-map matching-preferences principal {
    preferred-experience-levels: (list 4 uint),
    preferred-skills: (list 10 (string-ascii 50)),
    max-hourly-rate: uint,
    min-reputation: uint,
    availability-timezone: (string-ascii 10)
})

;; Dispute resolution
(define-map disputes uint {
    dispute-id: uint,
    agreement-id: uint,
    milestone-id: (optional uint),
    initiator: principal,
    respondent: principal,
    reason: (string-ascii 500),
    status: uint, ;; 1 = open, 2 = resolved, 3 = escalated
    votes-for-initiator: uint,
    votes-for-respondent: uint,
    resolution-deadline: uint
})

(define-data-var dispute-counter uint u0)

;; User Registration and Profile Management

(define-public (register-user (user-type uint) (hourly-rate uint) (skills (list 10 (string-ascii 50))) (experience-level uint))
    (let ((user-id (+ (var-get user-counter) u1))
          (user tx-sender))
        (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
        (asserts! (<= user-type u3) ERR_INVALID_USER_TYPE)
        (asserts! (>= user-type u1) ERR_INVALID_USER_TYPE)
        (asserts! (>= hourly-rate MIN_HOURLY_RATE) ERR_INVALID_AMOUNT)
        (asserts! (<= hourly-rate MAX_HOURLY_RATE) ERR_INVALID_AMOUNT)
        (asserts! (<= experience-level u4) ERR_INVALID_USER_TYPE)
        (asserts! (>= experience-level u1) ERR_INVALID_USER_TYPE)
        
        (map-set user-profiles user {
            user-id: user-id,
            user-type: user-type,
            reputation-score: u2500, ;; Start with 2.5 rating
            total-sessions: u0,
            completed-sessions: u0,
            hourly-rate: hourly-rate,
            skills: skills,
            experience-level: experience-level,
            is-active: true,
            registration-time: block-height
        })
        
        (var-set user-counter user-id)
        (ok user-id)))

(define-public (update-user-profile (hourly-rate uint) (skills (list 10 (string-ascii 50))) (is-active bool))
    (let ((user tx-sender)
          (existing-profile (unwrap! (map-get? user-profiles user) ERR_USER_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
        (asserts! (>= hourly-rate MIN_HOURLY_RATE) ERR_INVALID_AMOUNT)
        (asserts! (<= hourly-rate MAX_HOURLY_RATE) ERR_INVALID_AMOUNT)
        
        (map-set user-profiles user 
            (merge existing-profile {
                hourly-rate: hourly-rate,
                skills: skills,
                is-active: is-active
            }))
        (ok true)))

;; Mentorship Agreement Management

(define-public (create-mentorship-agreement (mentee principal) (total-amount uint) (estimated-hours uint) (skills-focus (list 5 (string-ascii 50))))
    (let ((agreement-id (+ (var-get agreement-counter) u1))
          (mentor tx-sender)
          (mentor-profile (unwrap! (map-get? user-profiles mentor) ERR_USER_NOT_FOUND))
          (mentee-profile (unwrap! (map-get? user-profiles mentee) ERR_USER_NOT_FOUND))
          (hourly-rate (get hourly-rate mentor-profile)))
        (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
        (asserts! (or (is-eq (get user-type mentor-profile) u1) (is-eq (get user-type mentor-profile) u3)) ERR_INVALID_USER_TYPE)
        (asserts! (or (is-eq (get user-type mentee-profile) u2) (is-eq (get user-type mentee-profile) u3)) ERR_INVALID_USER_TYPE)
        (asserts! (> total-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> estimated-hours u0) ERR_INVALID_AMOUNT)
        
        ;; Transfer STX to escrow
        (try! (stx-transfer? total-amount mentee (as-contract tx-sender)))
        
        (map-set mentorship-agreements agreement-id {
            agreement-id: agreement-id,
            mentor: mentor,
            mentee: mentee,
            total-amount: total-amount,
            hourly-rate: hourly-rate,
            estimated-hours: estimated-hours,
            skills-focus: skills-focus,
            status: u2, ;; active
            start-time: block-height,
            end-time: u0,
            milestones-total: u0,
            milestones-completed: u0
        })
        
        (map-set agreement-escrow agreement-id total-amount)
        (var-set agreement-counter agreement-id)
        (var-set total-mentorship-value (+ (var-get total-mentorship-value) total-amount))
        
        (ok agreement-id)))

;; Milestone Management

(define-public (create-milestone (agreement-id uint) (description (string-ascii 200)) (amount uint))
    (let ((milestone-id (+ (var-get milestone-counter) u1))
          (agreement (unwrap! (map-get? mentorship-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
          (user tx-sender))
        (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
        (asserts! (or (is-eq user (get mentor agreement)) (is-eq user (get mentee agreement))) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status agreement) u2) ERR_INVALID_USER_TYPE) ;; must be active
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        
        (map-set milestones milestone-id {
            milestone-id: milestone-id,
            agreement-id: agreement-id,
            description: description,
            amount: amount,
            status: u1, ;; pending
            completion-time: u0,
            mentor-approved: false,
            mentee-approved: false
        })
        
        ;; Update agreement milestone count
        (map-set mentorship-agreements agreement-id 
            (merge agreement { milestones-total: (+ (get milestones-total agreement) u1) }))
        
        (var-set milestone-counter milestone-id)
        (ok milestone-id)))

(define-public (approve-milestone (milestone-id uint))
    (let ((milestone (unwrap! (map-get? milestones milestone-id) ERR_MILESTONE_NOT_FOUND))
          (agreement (unwrap! (map-get? mentorship-agreements (get agreement-id milestone)) ERR_AGREEMENT_NOT_FOUND))
          (user tx-sender))
        (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
        (asserts! (or (is-eq user (get mentor agreement)) (is-eq user (get mentee agreement))) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status milestone) u1) ERR_MILESTONE_COMPLETED) ;; must be pending
        
        (if (is-eq user (get mentor agreement))
            (map-set milestones milestone-id (merge milestone { mentor-approved: true }))
            (map-set milestones milestone-id (merge milestone { mentee-approved: true })))
        
        ;; Check if both parties approved and process payment
        (let ((updated-milestone (unwrap! (map-get? milestones milestone-id) ERR_MILESTONE_NOT_FOUND)))
            (if (and (get mentor-approved updated-milestone) (get mentee-approved updated-milestone))
                (complete-milestone-payment milestone-id)
                (ok true)))))

(define-private (complete-milestone-payment (milestone-id uint))
    (let ((milestone (unwrap! (map-get? milestones milestone-id) ERR_MILESTONE_NOT_FOUND))
          (agreement (unwrap! (map-get? mentorship-agreements (get agreement-id milestone)) ERR_AGREEMENT_NOT_FOUND))
          (milestone-amount (get amount milestone))
          (platform-fee (/ (* milestone-amount PLATFORM_FEE_PERCENTAGE) u10000))
          (mentor-payment (- milestone-amount platform-fee)))
        
        ;; Pay mentor
        (try! (as-contract (stx-transfer? mentor-payment tx-sender (get mentor agreement))))
        
        ;; Collect platform fee
        (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
        
        ;; Update milestone status
        (map-set milestones milestone-id 
            (merge milestone { 
                status: u2,
                completion-time: block-height 
            }))
        
        ;; Update agreement milestone completion count
        (map-set mentorship-agreements (get agreement-id milestone)
            (merge agreement { milestones-completed: (+ (get milestones-completed agreement) u1) }))
        
        ;; Update escrow balance
        (let ((current-escrow (default-to u0 (map-get? agreement-escrow (get agreement-id milestone)))))
            (map-set agreement-escrow (get agreement-id milestone) (- current-escrow milestone-amount)))
        
        (ok true)))

;; Rating and Review System

(define-public (submit-rating (agreement-id uint) (rated-user principal) (rating uint) (review (string-ascii 500)))
    (let ((agreement (unwrap! (map-get? mentorship-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
          (rater tx-sender)
          (rated-profile (unwrap! (map-get? user-profiles rated-user) ERR_USER_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
        (asserts! (or (is-eq rater (get mentor agreement)) (is-eq rater (get mentee agreement))) ERR_UNAUTHORIZED)
        (asserts! (or (is-eq rated-user (get mentor agreement)) (is-eq rated-user (get mentee agreement))) ERR_UNAUTHORIZED)
        (asserts! (not (is-eq rater rated-user)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status agreement) u3) ERR_INVALID_USER_TYPE) ;; must be completed
        (asserts! (>= rating u1000) ERR_INVALID_RATING) ;; min 1.0
        (asserts! (<= rating u5000) ERR_INVALID_RATING) ;; max 5.0
        
        ;; Store rating
        (map-set session-ratings agreement-id {
            agreement-id: agreement-id,
            rater: rater,
            rated-user: rated-user,
            rating: rating,
            review: review,
            timestamp: block-height
        })
        
        ;; Update user reputation (simple average for now)
        (try! (update-user-reputation rated-user rating))
        
        (ok true)))

(define-private (update-user-reputation (user principal) (new-rating uint))
    (let ((profile (unwrap! (map-get? user-profiles user) ERR_USER_NOT_FOUND))
          (current-reputation (get reputation-score profile))
          (total-sessions (get total-sessions profile))
          (updated-reputation 
            (if (is-eq total-sessions u0)
                new-rating
                (/ (+ (* current-reputation total-sessions) new-rating) (+ total-sessions u1)))))
        
        (map-set user-profiles user 
            (merge profile { 
                reputation-score: updated-reputation,
                total-sessions: (+ total-sessions u1)
            }))
        (ok true)))

;; Administrative Functions

(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
        (var-set contract-paused true)
        (ok true)))

(define-public (unpause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
        (var-set contract-paused false)
        (ok true)))

(define-public (withdraw-platform-fees (recipient principal))
    (let ((fee-amount (var-get total-platform-fees)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
        (asserts! (> fee-amount u0) ERR_INSUFFICIENT_BALANCE)
        
        (var-set total-platform-fees u0)
        (try! (as-contract (stx-transfer? fee-amount tx-sender recipient)))
        (ok fee-amount)))

;; Read-only Functions

(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles user))

(define-read-only (get-mentorship-agreement (agreement-id uint))
    (map-get? mentorship-agreements agreement-id))

(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones milestone-id))

(define-read-only (get-agreement-escrow (agreement-id uint))
    (map-get? agreement-escrow agreement-id))

(define-read-only (get-platform-stats)
    {
        total-users: (var-get user-counter),
        total-agreements: (var-get agreement-counter),
        total-milestones: (var-get milestone-counter),
        total-platform-fees: (var-get total-platform-fees),
        total-mentorship-value: (var-get total-mentorship-value),
        contract-paused: (var-get contract-paused)
    })

(define-read-only (get-session-rating (agreement-id uint))
    (map-get? session-ratings agreement-id))
