# Stands in for tofu. STANDIN says how an apply goes: well, not at all, or
# halfway, or so that the state cannot be written.
case $1 in
  init) echo "init says nothing of use" ;;
  plan)
    touch tfplan
    echo "Plan: 1 to add, 0 to change, 0 to destroy."
    ;;
  apply)
    [ -e tfplan ] || exit 9
    [ "${STANDIN:-well}" != "not at all" ] || exit 7
    case ${STANDIN:-well} in
      unwritten | strange)
        jq --arg how "$STANDIN" '.serial += 1 | if $how == "strange" then .lineage = "another" else . end' terraform.tfstate >errored.tfstate
        rm terraform.tfstate.backup
        mkdir terraform.tfstate.backup
        exit 6
        ;;
    esac
    cp terraform.tfstate terraform.tfstate.backup
    jq '.serial += 1 | .encrypted_data += "x"' terraform.tfstate.backup >terraform.tfstate
    if [ "${STANDIN:-well}" = plain ]; then echo '{"resources": []}' >terraform.tfstate; fi
    [ "${STANDIN:-well}" != halfway ] || exit 8
    ;;
  state) jq -r '"serial \(.serial)"' terraform.tfstate ;;
  *) exit 9 ;;
esac
