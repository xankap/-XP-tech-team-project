-- Migration 015: Extended hardware telemetry fields (temperature, battery temp, cylinder weights, fault alert)

alter table public.meter_readings add column if not exists temperature_c numeric(6,2);
alter table public.meter_readings add column if not exists battery_temp_c numeric(6,2);
alter table public.meter_readings add column if not exists empty_cylinder_kg numeric(6,3);
alter table public.meter_readings add column if not exists gas_capacity_kg numeric(6,3);
alter table public.meter_readings add column if not exists extra_weight_kg numeric(6,3);
alter table public.meter_readings add column if not exists fault_alert text;
