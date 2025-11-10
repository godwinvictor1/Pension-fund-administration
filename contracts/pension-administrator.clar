;; Pension Fund Administrator Smart Contract
;; Manages employee contributions, investment portfolios, pension benefit calculations, and retirement payouts

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-not-eligible (err u106))
(define-constant err-already-retired (err u107))
(define-constant err-invalid-allocation (err u108))

;; Data Variables
(define-data-var total-participants uint u0)
(define-data-var total-contributions uint u0)
(define-data-var total-payouts uint u0)
(define-data-var minimum-contribution uint u100)
(define-data-var retirement-age uint u65)

;; Data Maps
(define-map participants
    principal
    {
        enrolled-at: uint,
        total-contributed: uint,
        account-balance: uint,
        years-of-service: uint,
        is-retired: bool,
        retirement-date: (optional uint),
        investment-allocation: (string-ascii 20)
    }
)

(define-map contributions
    {participant: principal, contribution-id: uint}
    {
        amount: uint,
        timestamp: uint,
        contribution-type: (string-ascii 20)
    }
)

(define-map participant-contribution-count principal uint)

(define-map investment-portfolios
    principal
    {
        conservative: uint,
        moderate: uint,
        aggressive: uint,
        total-returns: uint
    }
)

(define-map benefit-calculations
    principal
    {
        base-benefit: uint,
        service-multiplier: uint,
        total-benefit: uint,
        calculated-at: uint
    }
)

(define-map payout-records
    {participant: principal, payout-id: uint}
    {
        amount: uint,
        timestamp: uint,
        payout-type: (string-ascii 20)
    }
)

(define-map participant-payout-count principal uint)

(define-map compliance-records
    principal
    {
        last-audit: uint,
        compliance-status: bool,
        violations: uint
    }
)

;; Read-only functions
(define-read-only (get-participant (participant principal))
    (ok (map-get? participants participant))
)

(define-read-only (get-account-balance (participant principal))
    (ok (get account-balance (default-to 
        {enrolled-at: u0, total-contributed: u0, account-balance: u0, years-of-service: u0, 
         is-retired: false, retirement-date: none, investment-allocation: "moderate"}
        (map-get? participants participant))))
)

(define-read-only (get-contribution (participant principal) (contribution-id uint))
    (ok (map-get? contributions {participant: participant, contribution-id: contribution-id}))
)

(define-read-only (get-investment-portfolio (participant principal))
    (ok (map-get? investment-portfolios participant))
)

(define-read-only (get-benefit-calculation (participant principal))
    (ok (map-get? benefit-calculations participant))
)

(define-read-only (get-total-contributions)
    (ok (var-get total-contributions))
)

(define-read-only (get-total-participants)
    (ok (var-get total-participants))
)

(define-read-only (get-retirement-eligibility (participant principal))
    (let
        (
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
            (min-retirement-age (var-get retirement-age))
        )
        (ok (>= (get years-of-service participant-data) min-retirement-age))
    )
)

(define-read-only (get-compliance-status (participant principal))
    (ok (map-get? compliance-records participant))
)

;; Public functions
(define-public (register-participant)
    (let
        (
            (participant tx-sender)
        )
        (asserts! (is-none (map-get? participants participant)) err-already-exists)
        (map-set participants participant
            {
                enrolled-at: stacks-block-height,
                total-contributed: u0,
                account-balance: u0,
                years-of-service: u0,
                is-retired: false,
                retirement-date: none,
                investment-allocation: "moderate"
            }
        )
        (map-set participant-contribution-count participant u0)
        (map-set participant-payout-count participant u0)
        (map-set investment-portfolios participant
            {
                conservative: u0,
                moderate: u0,
                aggressive: u0,
                total-returns: u0
            }
        )
        (map-set compliance-records participant
            {
                last-audit: stacks-block-height,
                compliance-status: true,
                violations: u0
            }
        )
        (var-set total-participants (+ (var-get total-participants) u1))
        (ok true)
    )
)

(define-public (make-contribution (amount uint) (contribution-type (string-ascii 20)))
    (let
        (
            (participant tx-sender)
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
            (contribution-count (default-to u0 (map-get? participant-contribution-count participant)))
        )
        (asserts! (>= amount (var-get minimum-contribution)) err-invalid-amount)
        (asserts! (not (get is-retired participant-data)) err-already-retired)
        
        (map-set contributions 
            {participant: participant, contribution-id: contribution-count}
            {
                amount: amount,
                timestamp: stacks-block-height,
                contribution-type: contribution-type
            }
        )
        
        (map-set participants participant
            (merge participant-data {
                total-contributed: (+ (get total-contributed participant-data) amount),
                account-balance: (+ (get account-balance participant-data) amount)
            })
        )
        
        (map-set participant-contribution-count participant (+ contribution-count u1))
        (var-set total-contributions (+ (var-get total-contributions) amount))
        (ok true)
    )
)

(define-public (allocate-investment (conservative-pct uint) (moderate-pct uint) (aggressive-pct uint))
    (let
        (
            (participant tx-sender)
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
            (portfolio (unwrap! (map-get? investment-portfolios participant) err-not-found))
            (total-balance (get account-balance participant-data))
        )
        (asserts! (is-eq (+ (+ conservative-pct moderate-pct) aggressive-pct) u100) err-invalid-allocation)
        
        (map-set investment-portfolios participant
            {
                conservative: (/ (* total-balance conservative-pct) u100),
                moderate: (/ (* total-balance moderate-pct) u100),
                aggressive: (/ (* total-balance aggressive-pct) u100),
                total-returns: (get total-returns portfolio)
            }
        )
        (ok true)
    )
)

(define-public (update-years-of-service (participant principal) (years uint))
    (let
        (
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set participants participant
            (merge participant-data {years-of-service: years})
        )
        (ok true)
    )
)

(define-public (calculate-benefits (participant principal))
    (let
        (
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
            (total-contributed (get total-contributed participant-data))
            (years-service (get years-of-service participant-data))
            (base-benefit total-contributed)
            (service-multiplier (+ u100 (* years-service u2)))
            (total-benefit (/ (* base-benefit service-multiplier) u100))
        )
        (map-set benefit-calculations participant
            {
                base-benefit: base-benefit,
                service-multiplier: service-multiplier,
                total-benefit: total-benefit,
                calculated-at: stacks-block-height
            }
        )
        (ok total-benefit)
    )
)

(define-public (initiate-retirement)
    (let
        (
            (participant tx-sender)
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
            (years-service (get years-of-service participant-data))
        )
        (asserts! (>= years-service (var-get retirement-age)) err-not-eligible)
        (asserts! (not (get is-retired participant-data)) err-already-retired)
        
        (map-set participants participant
            (merge participant-data {
                is-retired: true,
                retirement-date: (some stacks-block-height)
            })
        )
        (try! (calculate-benefits participant))
        (ok true)
    )
)

(define-public (process-payout (amount uint) (payout-type (string-ascii 20)))
    (let
        (
            (participant tx-sender)
            (participant-data (unwrap! (map-get? participants participant) err-not-found))
            (payout-count (default-to u0 (map-get? participant-payout-count participant)))
            (current-balance (get account-balance participant-data))
        )
        (asserts! (get is-retired participant-data) err-not-eligible)
        (asserts! (>= current-balance amount) err-insufficient-balance)
        
        (map-set payout-records
            {participant: participant, payout-id: payout-count}
            {
                amount: amount,
                timestamp: stacks-block-height,
                payout-type: payout-type
            }
        )
        
        (map-set participants participant
            (merge participant-data {
                account-balance: (- current-balance amount)
            })
        )
        
        (map-set participant-payout-count participant (+ payout-count u1))
        (var-set total-payouts (+ (var-get total-payouts) amount))
        (ok true)
    )
)

(define-public (update-compliance-status (participant principal) (status bool))
    (let
        (
            (compliance-data (default-to 
                {last-audit: u0, compliance-status: true, violations: u0}
                (map-get? compliance-records participant)))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set compliance-records participant
            (merge compliance-data {
                last-audit: stacks-block-height,
                compliance-status: status,
                violations: (if status (get violations compliance-data) (+ (get violations compliance-data) u1))
            })
        )
        (ok true)
    )
)

(define-public (set-minimum-contribution (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set minimum-contribution amount)
        (ok true)
    )
)

(define-public (set-retirement-age (age uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set retirement-age age)
        (ok true)
    )
)

