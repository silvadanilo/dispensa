defmodule Dispensa.Accounts do
  @moduledoc """
  Invite-only accounts. The existing owner's password stays in the server
  environment. A nickname never selects the owner or a kitchen document.
  """
  use Ecto.Schema
  import Ecto.Query
  alias Dispensa.Repo

  @iterations 600_000
  @invite_ttl 7 * 86_400
  @session_ttl 30 * 86_400

  schema "accounts" do
    field :username, :string
    field :password_hash, :binary, redact: true
    field :password_salt, :binary, redact: true
    field :iterations, :integer
    timestamps(type: :utc_datetime, updated_at: false)
  end

  def session_ttl, do: @session_ttl
  def default_iterations, do: @iterations
  defp iterations, do: Application.get_env(:dispensa, :pbkdf2_iterations, @iterations)

  def invite(:home) do
    code =
      :crypto.strong_rand_bytes(15)
      |> Base.encode32()
      |> String.codepoints()
      |> Enum.chunk_every(4)
      |> Enum.join("-")

    now = now()
    Repo.delete_all(from i in "account_invitations", where: i.expires_at <= ^now)

    {1, [%{id: id}]} =
      Repo.insert_all(
        "account_invitations",
        [%{digest: invite_digest(code), expires_at: now + @invite_ttl}],
        returning: [:id]
      )

    {:ok, id, code}
  end

  def invite(_), do: :error

  def list_invitations(:home) do
    now = now()

    Repo.all(
      from i in "account_invitations",
        where: i.expires_at > ^now,
        select: %{id: i.id, expires_at: i.expires_at},
        order_by: [desc: i.id]
    )
  end

  def list_invitations(_), do: []

  def revoke_invitation(:home, id)
      when is_integer(id) and id > 0 and id <= 9_223_372_036_854_775_807 do
    Repo.delete_all(from i in "account_invitations", where: i.id == ^id)
    :ok
  end

  def revoke_invitation(_, _), do: :error

  def register(%{"username" => raw, "password" => password, "invite_token" => code})
      when is_binary(password) and is_binary(code) and byte_size(code) <= 64 do
    username = nickname(raw)
    digest = invite_digest(code)

    cond do
      is_nil(username) ->
        {:error, :username}

      byte_size(password) > 256 or not String.valid?(password) or String.length(password) < 12 ->
        {:error, :password}

      not Repo.exists?(open_invite(digest)) ->
        {:error, :invite}

      true ->
        salt = :crypto.strong_rand_bytes(16)
        iters = iterations()

        attrs = %{
          username: username,
          password_salt: salt,
          iterations: iters,
          password_hash: derive(password, salt, iters)
        }

        # Consume and create in a single transaction. Losing a race cannot
        # create a second member. An unavailable name preserves the invite.
        Repo.transaction(fn ->
          case Repo.delete_all(open_invite(digest)) do
            {1, _} -> :ok
            _ -> Repo.rollback(:invite)
          end

          changeset =
            %__MODULE__{}
            |> Ecto.Changeset.change(attrs)
            |> Ecto.Changeset.unique_constraint(:username)

          case Repo.insert(changeset) do
            {:ok, user} -> user.id
            {:error, _} -> Repo.rollback(:taken)
          end
        end)
    end
  end

  def register(_), do: {:error, :invite}

  defp open_invite(digest) do
    now = now()
    from i in "account_invitations", where: i.digest == ^digest and i.expires_at > ^now
  end

  defp invite_digest(code) do
    code |> String.replace(~r/[-\s]/, "") |> String.upcase(:ascii) |> digest()
  end

  defp nickname(raw) when is_binary(raw) and byte_size(raw) <= 64 do
    name = raw |> String.trim() |> String.downcase(:ascii)
    if name =~ ~r/\A[a-z0-9][a-z0-9._-]{2,31}\z/, do: name
  end

  defp nickname(_), do: nil

  def verify(raw, password) when is_binary(password) and byte_size(password) in 1..256 do
    username = nickname(raw)

    case username && Repo.get_by(__MODULE__, username: username) do
      nil ->
        # Keep the expensive step independent of whether the nickname exists.
        derive(password, <<0::128>>, iterations())
        :error

      user ->
        hashed = derive(password, user.password_salt, user.iterations)

        if Plug.Crypto.secure_compare(hashed, user.password_hash),
          do: {:ok, user.id},
          else: :error
    end
  end

  def verify(_, _), do: :error

  defp derive(password, salt, iterations),
    do: :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, 32)

  def active?(id), do: Repo.exists?(from u in __MODULE__, where: u.id == ^id)

  # Membership and revocation must refer to the same database snapshot.
  def session_active?(:home, session_id), do: not revoked?(session_id)

  def session_active?({:user, id}, session_id) do
    hashed = digest(session_id)

    Repo.exists?(
      from u in __MODULE__,
        where:
          u.id == ^id and
            not exists(from r in "revoked_sessions", where: r.digest == ^hashed, select: 1)
    )
  end

  # Store only hashes of server-generated IDs, including older owner sessions.
  def revoke_session(id) do
    now = now()
    Repo.delete_all(from r in "revoked_sessions", where: r.expires_at <= ^now)

    Repo.insert_all(
      "revoked_sessions",
      [%{digest: digest(id), expires_at: now + @session_ttl + 60}],
      on_conflict: :nothing
    )

    :ok
  end

  def revoked?(id) do
    hashed = digest(id)
    Repo.exists?(from r in "revoked_sessions", where: r.digest == ^hashed)
  end

  # Fixed windows in PostgreSQL work across concurrent app processes. The
  # peer address may be the shared reverse proxy, so its ceiling is higher.
  def allow_attempt?(ip, raw, action) do
    now = now()
    window = div(now, 60)
    Repo.delete_all(from l in "login_limits", where: l.expires_at <= ^now)

    take_attempt({:peer, ip}, window, 60) and
      case action do
        :register ->
          true

        :ai_config ->
          take_attempt({:ai_config, :home}, window, 10)

        _ ->
          bucket =
            cond do
              raw in [nil, ""] -> :home
              name = nickname(raw) -> name
              true -> :invalid
            end

          take_attempt({:login, bucket}, window, 10)
      end
  end

  defp take_attempt(key, window, limit) do
    bucket = digest(:erlang.term_to_binary({key, window}))

    {1, [%{attempts: n}]} =
      Repo.insert_all(
        "login_limits",
        [%{bucket: bucket, attempts: 1, expires_at: (window + 2) * 60}],
        conflict_target: [:bucket],
        on_conflict: [inc: [attempts: 1]],
        returning: [:attempts]
      )

    n <= limit
  end

  defp digest(data), do: :crypto.hash(:sha256, data)
  defp now, do: System.system_time(:second)
end
