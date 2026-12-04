-- Chạy toàn bộ file này trong Supabase → SQL Editor
create table allowed_riders(id text primary key, name text not null);          -- danh sách rider do quản lý cấp
create table settings(key text primary key, value text not null);
insert into settings values('anchor', to_char((now() at time zone 'Asia/Ho_Chi_Minh')::date,'YYYY-MM-DD')); -- ngày bắt đầu chu kỳ 30 ngày
create table profiles(user_id uuid primary key references auth.users on delete cascade, rider_id text unique not null, name text not null);
create table entries(user_id uuid references auth.users on delete cascade, day date, counts int[] not null, updated_at timestamptz default now(), primary key(user_id,day));
alter table allowed_riders enable row level security; alter table settings enable row level security;
alter table profiles enable row level security; alter table entries enable row level security;
create policy own_profile on profiles for select using (user_id=auth.uid());
create policy own_entries on entries for select using (user_id=auth.uid());   -- rider chỉ ĐỌC; ghi qua save_entry

create function handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare a allowed_riders; begin
  select * into a from allowed_riders where lower(id)=split_part(new.email,'@',1);
  if not found then raise exception 'ID chưa được cấp'; end if;
  insert into profiles values(new.id,a.id,a.name); return new; end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

create function get_state() returns json language sql security definer set search_path=public stable as $$
  select json_build_object('now',now(),'anchor',(select value from settings where key='anchor'),'id',p.rider_id,'name',p.name)
  from profiles p where p.user_id=auth.uid() $$;

create function save_entry(p_counts int[]) returns void language plpgsql security definer set search_path=public as $$
declare t timestamp := now() at time zone 'Asia/Ho_Chi_Minh';
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if t::time >= time '23:59:00' then raise exception 'Đã quá 23:59:00, hôm nay tính OFF'; end if;
  if array_length(p_counts,1)<>7 or exists(select 1 from unnest(p_counts) x where x<0 or x>9999) then raise exception 'Dữ liệu không hợp lệ'; end if;
  insert into entries(user_id,day,counts) values(auth.uid(),t::date,p_counts)
  on conflict(user_id,day) do update set counts=excluded.counts, updated_at=now();
end $$;
revoke all on function get_state(), save_entry(int[]) from public, anon;
grant execute on function get_state(), save_entry(int[]) to authenticated;

-- Thêm rider (mỗi dòng 1 người):
insert into allowed_riders values ('R01','Nguyễn Văn A'),('R02','Trần Văn B');
-- Quản lý xem số đơn: select p.rider_id,p.name,e.day,e.counts from entries e join profiles p using(user_id) order by day desc;
