defmodule Ecohabits.CalendarioTest do
  use ExUnit.Case, async: true

  alias Ecohabits.Calendario

  test "à noite no Brasil ainda é o mesmo dia, embora em UTC já seja o seguinte" do
    # 21h30 de 9 de março em Brasília
    assert Calendario.hoje(~U[2026-03-10 00:30:00Z]) == ~D[2026-03-09]
  end

  test "o dia vira à meia-noite local" do
    assert Calendario.hoje(~U[2026-03-10 02:59:59Z]) == ~D[2026-03-09]
    assert Calendario.hoje(~U[2026-03-10 03:00:00Z]) == ~D[2026-03-10]
  end

  test "atravessa mês e ano" do
    assert Calendario.hoje(~U[2027-01-01 01:00:00Z]) == ~D[2026-12-31]
  end
end
