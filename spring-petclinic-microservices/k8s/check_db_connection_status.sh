#!/bin/bash
check() {
  name=$1; port=$2; expected=$3
  host=$(kubectl -n petclinic exec deploy/$name-service -- printenv MYSQL_HOST)
  if kubectl -n petclinic exec deploy/$name-service -- wget -qO- http://localhost:$port/actuator/health/db | grep -q '"status":"UP"' && [ "$host" = "$expected" ]; then
    echo "${name^}-db connection OK (host: $host)"
  else
    echo "${name^}-db connection FAILED (host: $host)"
  fi
}

check customers 8081 customers-db-mysql
check vets      8083 vets-db-mysql
check visits    8082 visits-db-mysql