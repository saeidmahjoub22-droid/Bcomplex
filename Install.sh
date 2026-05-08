prompt_uuid() {
    local value=""
    echo ""
    echo -e "${BLU}=== UUID Configuration ===${NC}"
    echo "Press ENTER to auto-generate a valid UUID"
    echo ""
    read -rp "$(echo -e "${BLU}UUID${NC}: ")" value || true

    # Trim whitespace
    value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

    if [[ -z "$value" ]]; then
        log_info "Generating UUID..."
        value="$(generate_uuid)" || die "Failed to generate UUID"
        log_info "Generated UUID: ${value}"
    fi

    echo "$value"
}
