defmodule Sippet.URI do
  @moduledoc """
  Utilities for working with SIP-URIs.

  This module provides functions for working with URIs (for example, parsing
  SIP-URIs, encoding parameters or header strings).
  """

  defstruct scheme: nil,
            userinfo: nil,
            authority: nil,
            parameters: nil,
            headers: nil,
            host: nil,
            port: nil

  @type t :: %__MODULE__{
          scheme: nil | binary,
          userinfo: nil | binary,
          authority: nil | binary,
          parameters: nil | binary,
          headers: nil | binary,
          host: nil | binary,
          port: nil | :inet.port_number()
        }

  @doc """
  Returns the default port for a given SIP scheme.
  If the scheme is unknown to the `Sippet.URI` module, this function returns
  `nil`.

  ## Examples

      iex> Sippet.URI.default_port("sip")
      5060
      iex> Sippet.URI.default_port("ponzi")
      nil
  """
  @spec default_port(binary) :: nil | non_neg_integer
  def default_port(scheme) do
    case scheme do
      "sip" -> 5060
      "sips" -> 5061
      _ -> nil
    end
  end

  @doc """
  Encodes an enumerable into a "uri-parameters" string.

  Takes an enumerable that enumerates as a list of two-element tuples (e.g., a
  map or a keyword list) and returns a string in the form of
  `;key1=value1;key2=value2...` where keys and values are encoded as per
  `encode_paramchar/1`. Keys and values can be any term that implements the
  `String.Chars` protocol, except lists which are explicitly forbidden.

  ## Examples

      iex> hd = %{"foo" => 1, "bar" => 2}
      iex> Sippet.URI.encode_parameters(hd)
      ";bar=2;foo=1"
      iex> parameters = %{"key" => "value with spaces"}
      iex> Sippet.URI.encode_parameters(parameters)
      ";key=value%20with%20spaces"
      iex> Sippet.URI.encode_parameters %{key: [:a, :list]}
      ** (ArgumentError) encode_parameters/1 values cannot be lists, got: [:a, :list]
  """
  @spec encode_parameters(term) :: binary
  def encode_parameters(enumerable),
    do: wrap("encode_parameters/1", ";", ";", enumerable, &encode_paramchar/1)

  defp wrap(function_name, first_character, separator, enumerable, encode) do
    first_character <>
      Enum.map_join(enumerable, separator, &encode_pair(function_name, encode, &1))
  end

  defp encode_pair(function_name, _encode, {key, _}) when is_list(key) do
    raise ArgumentError,
          function_name <>
            " keys cannot be lists, " <>
            "got: #{inspect(key)}"
  end

  defp encode_pair(function_name, _encode, {_, value}) when is_list(value) do
    raise ArgumentError,
          function_name <>
            " values cannot be lists, " <>
            "got: #{inspect(value)}"
  end

  defp encode_pair(_function_name, encode, {key, nil}) do
    encode.(Kernel.to_string(key))
  end

  defp encode_pair(_function_name, encode, {key, value}) do
    encode.(Kernel.to_string(key)) <>
      "=" <> encode.(Kernel.to_string(value))
  end

  @doc """
  Decodes a "uri-parameters" string into a map.

  Given a "uri-parameters" string of the form of `;key1=value1;key2=value2...`,
  this function inserts each key-value pair in the query string as one entry in
  the given `map`. Keys and values in the resulting map will be binaries. Keys
  and values will be percent-unescaped.

  Use `parameters_decoder/1` if you want to iterate over each value manually.

  ## Examples

      iex> Sippet.URI.decode_parameters(";foo=1;bar=2")
      %{"bar" => "2", "foo" => "1"}

  """
  @spec decode_parameters(binary) :: map
  def decode_parameters(parameters, map \\ %{}) do
    if parameters == nil do
      map
    else
      unwrap("decode_parameters/1", ";", ";", parameters, map)
    end
  end

  defp unwrap(function_name, first_character, separator, string, map) do
    middle = remove_first_char(function_name, string, first_character)
    decode_into_map(middle, map, separator)
  end

  defp remove_first_char(function_name, string, first_character) do
    cond do
      string == "" ->
        ""

      String.starts_with?(string, first_character) ->
        String.slice(string, 1, String.length(string) - 1)

      :otherwise ->
        raise ArgumentError,
              function_name <>
                " string has to start with '" <>
                first_character <> "', got: #{inspect(string)}"
    end
  end

  defp decode_into_map(parameters, map, separator) do
    case decode_next_pair(parameters, separator) do
      nil ->
        map

      {{key, value}, rest} ->
        decode_into_map(rest, Map.put(map, key, value), separator)
    end
  end

  defp decode_next_pair("", _separator), do: nil

  defp decode_next_pair(string, separator) do
    {undecoded_next_pair, rest} =
      case :binary.split(string, separator) do
        [next_pair, rest] -> {next_pair, rest}
        [next_pair] -> {next_pair, ""}
      end

    next_pair =
      case :binary.split(undecoded_next_pair, "=") do
        [key, value] -> {percent_unescape(key), percent_unescape(value)}
        [key] -> {percent_unescape(key), nil}
      end

    {next_pair, rest}
  end

  @doc """
  Returns a stream of two-element tuples representing key-value pairs in the
  given `parameters`.

  Key and value in each tuple will be binaries and will be percent-unescaped.

  ## Examples

      iex> Sippet.URI.parameters_decoder(";foo=1;bar=2") |> Enum.to_list()
      [{"foo", "1"}, {"bar", "2"}]

  """
  @spec parameters_decoder(binary) :: Enumerable.t()
  def parameters_decoder(parameters) when is_binary(parameters) do
    middle = remove_first_char("parameters_decoder/1", parameters, ";")
    Stream.unfold(middle, &decode_next_pair(&1, ";"))
  end

  @doc """
  Encodes an enumerable into a "headers" string.

  Takes an enumerable that enumerates as a list of two-element tuples (e.g., a
  map or a keyword list) and returns a string in the form of
  `?key1=value1&key2=value2...` where keys and values are encoded as per
  `encode_header/1`. Keys and values can be any term that implements the
  `String.Chars` protocol, except lists which are explicitly forbidden.

  ## Examples

      iex> hd = %{"foo" => 1, "bar" => 2}
      iex> Sippet.URI.encode_headers(hd)
      "?bar=2&foo=1"
      iex> headers = %{"key" => "value with spaces"}
      iex> Sippet.URI.encode_headers(headers)
      "?key=value%20with%20spaces"
      iex> Sippet.URI.encode_headers %{key: [:a, :list]}
      ** (ArgumentError) encode_headers/1 values cannot be lists, got: [:a, :list]

  """
  @spec encode_headers(term) :: binary
  def encode_headers(enumerable),
    do: wrap("encode_headers/1", "?", "&", enumerable, &encode_hnvchar/1)

  @doc """
  Decodes a "headers" string into a map.

  Given a "headers" string of the form of `?key1=value1&key2=value2...`,
  this function inserts each key-value pair in the query string as one entry in
  the given `map`. Keys and values in the resulting map will be binaries. Keys
  and values will be percent-unescaped.

  Use `headers_decoder/1` if you want to iterate over each value manually.

  ## Examples

      iex> Sippet.URI.decode_headers("?foo=1&bar=2")
      %{"bar" => "2", "foo" => "1"}
  """
  @spec decode_headers(binary) :: map
  def decode_headers(headers, map \\ %{}) do
    if headers == nil do
      map
    else
      unwrap("decode_headers/1", "?", "&", headers, map)
    end
  end

  @doc """
  Returns a stream of two-element tuples representing key-value pairs in the
  given `headers`.

  Key and value in each tuple will be binaries and will be percent-unescaped.

  ## Examples

      iex> Sippet.URI.headers_decoder("?foo=1&bar=2") |> Enum.to_list()
      [{"foo", "1"}, {"bar", "2"}]
  """
  @spec headers_decoder(binary) :: Enumerable.t()
  def headers_decoder(headers) when is_binary(headers) do
    middle = remove_first_char("headers_decoder/1", headers, "?")
    Stream.unfold(middle, &decode_next_pair(&1, "&"))
  end

  @doc """
  Encodes a string as "paramchar".

  ## Example

      iex> Sippet.URI.encode_paramchar("put: it+й")
      "put:%20it+%D0%B9"

  """
  @spec encode_paramchar(binary) :: binary
  def encode_paramchar(string) when is_binary(string) do
    URI.encode(string, fn char ->
      cond do
        char_param_unreserved?(char) -> true
        char_unreserved?(char) -> true
        :otherwise -> false
      end
    end)
  end

  @doc """
  Encodes a string as "hname" / "hvalue".

  ## Example

      iex> Sippet.URI.encode_hnvchar("put: it+й")
      "put:%20it+%D0%B9"

  """
  @spec encode_hnvchar(binary) :: binary
  def encode_hnvchar(string) when is_binary(string) do
    URI.encode(string, fn char ->
      cond do
        char_hnv_unreserved?(char) -> true
        char_unreserved?(char) -> true
        :otherwise -> false
      end
    end)
  end

  @doc """
  Decodes an encoded string, transforming any percent encoding back to
  corresponding characters.

  ## Examples

      iex> Sippet.URI.percent_unescape("%3Call%20in%2F")
      "<all in/"
  """
  @spec percent_unescape(binary) :: binary
  def percent_unescape(string), do: URI.decode(string)

  @doc """
  Checks if the character is an "unreserved" character in a SIP-URI.

  ## Examples

      iex> Sippet.URI.char_unreserved?(?~)
      true

  """
  @spec char_unreserved?(char) :: boolean
  def char_unreserved?(char) when char in 0..0x10FFFF do
    cond do
      char in ?a..?z -> true
      char in ?A..?Z -> true
      char in ?0..?9 -> true
      char in '-_.!~*\'()' -> true
      :otherwise -> false
    end
  end

  @doc """
  Checks if the character is an "param-unreserved" character in a SIP-URI.

  ## Examples

      iex> Sippet.URI.char_param_unreserved?(?~)
      false

  """
  @spec char_param_unreserved?(char) :: boolean
  def char_param_unreserved?(char) when char in 0..0x10FFFF,
    do: char in '[]/:&+$'

  @doc """
  Checks if the character is an "hnv-unreserved" character in a SIP-URI.

  ## Examples

      iex> Sippet.URI.char_hnv_unreserved?(?:)
      true
  """
  @spec char_hnv_unreserved?(char) :: boolean
  def char_hnv_unreserved?(char) when char in 0..0x10FFFF,
    do: char in '[]/?:+$'

  @doc """
  Parses a well-formed SIP-URI reference into its components.

  Note this function expects a well-formed SIP-URI and does not perform
  any validation. See the "Examples" section below for examples of how
  `Sippet.URI.parse/1` can be used to parse a wide range of URIs.
  When a SIP-URI is given without a port, the value returned by
  `Sippet.URI.default_port/1` for the SIP-URI's scheme is used for the `:port`
  field. Telephone subscriber parameters before `@`, such as `phone-context`,
  stay in `:userinfo`; only parameters after the host go into `:parameters`.
  If a `%Sippet.URI{}` struct is given to this function, this function returns it
  unmodified.

  ## Examples

      iex> Sippet.URI.parse("sip:user@host?Call-Info=%3Chttp://www.foo.com%3E&Subject=foo")
      {:ok, %Sippet.URI{scheme: "sip", userinfo: "user", authority: "user@host",
                  host: "host", port: 5060, parameters: nil,
                  headers: "?Call-Info=%3Chttp://www.foo.com%3E&Subject=foo"}}
      iex> Sippet.URI.parse("sip:user@host;transport=FOO")
      {:ok, %Sippet.URI{scheme: "sip", userinfo: "user", authority: "user@host",
                  host: "host", port: 5060, parameters: ";transport=FOO",
                  headers: nil}}
      iex> Sippet.URI.parse("sip:user@host")
      {:ok, %Sippet.URI{scheme: "sip", userinfo: "user", authority: "user@host",
                  host: "host", port: 5060, parameters: nil,
                  headers: nil}}
  """
  @spec parse(t | binary) :: {:ok, t} | {:error, reason :: term}
  def parse(%URI{} = uri), do: uri

  def parse(string) when is_binary(string) do
    case split_uri(string) do
      {scheme, authority, parameters, headers} ->
        {userinfo, host, port} = split_authority(authority)

        scheme = downcase_scheme(scheme)
        port = port || default_port(scheme)

        {:ok,
         %Sippet.URI{
           scheme: scheme,
           userinfo: userinfo,
           authority: authority,
           parameters: parameters,
           headers: headers,
           host: host,
           port: port
         }}

      :error ->
        {:error, :invalid}
    end
  end

  @doc """
  Parses a well-formed SIP-URI reference into its components.

  If invalid, raises an exception.
  """
  @spec parse!(t | binary) :: t | no_return
  def parse!(%URI{} = uri), do: uri

  def parse!(string) when is_binary(string) do
    case parse(string) do
      {:ok, message} ->
        message

      {:error, reason} ->
        raise ArgumentError,
              "cannot convert #{inspect(string)} to SIP-URI, " <>
                "reason: #{inspect(reason)}"
    end
  end

  # The functions below split URIs with binary matching. They reproduce
  # exactly the results of the regular expressions used previously, which
  # are kept in the test suite as a differential reference:
  #
  #   sip/sips (case-insensitive):
  #     ^((sips?):)((?:[a-z0-9_.!~*'()%&=$+,;?/:#-]+@)?[^;?]+)([^?]*)(\?.*)?
  #   other schemes:
  #     ^(([^:;?]+):)([^;?]+)([^?]*)(\?.*)?
  #   authority:
  #     (^(.*)@)?(\[[a-zA-Z0-9:.]*\]|[^:]*)(:(\d*))?
  #
  # Empty components are returned as `nil`.

  # RFC 3261 allows semicolons and question marks in SIP userinfo.
  defguardp is_userinfo_char(c)
            when c in ?a..?z or c in ?A..?Z or c in ?0..?9 or
                   c in ~c"_.!~*'()%&=$+,;?/:#-"

  defguardp is_ipv6_char(c)
            when c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c == ?: or c == ?.

  defp split_uri(<<s, i, p, ?:, rest::binary>> = string)
       when s in ~c"sS" and i in ~c"iI" and p in ~c"pP",
       do: split_sip(binary_part(string, 0, 3), rest)

  defp split_uri(<<s, i, p, s2, ?:, rest::binary>> = string)
       when s in ~c"sS" and i in ~c"iI" and p in ~c"pP" and s2 in ~c"sS",
       do: split_sip(binary_part(string, 0, 4), rest)

  defp split_uri(string) do
    case scheme_length(string, 0) do
      :error ->
        :error

      length ->
        <<scheme::binary-size(^length), ?:, rest::binary>> = string
        split_tail(scheme, rest, host_part_length(rest, 0))
    end
  end

  defp scheme_length(<<?:, _::binary>>, length) when length > 0, do: length

  defp scheme_length(<<c, rest::binary>>, length) when c != ?: and c != ?; and c != ??,
    do: scheme_length(rest, length + 1)

  defp scheme_length(_, _), do: :error

  defp split_sip(scheme, rest) do
    with_userinfo =
      case userinfo_length(rest, 0) do
        0 ->
          0

        length ->
          <<_::binary-size(^length), ?@, host_part::binary>> = rest

          case host_part_length(host_part, 0) do
            0 -> 0
            host_length -> length + 1 + host_length
          end
      end

    case with_userinfo do
      0 -> split_tail(scheme, rest, host_part_length(rest, 0))
      length -> split_tail(scheme, rest, length)
    end
  end

  # Length of a non-empty userinfo directly followed by '@', or 0.
  defp userinfo_length(<<c, rest::binary>>, length) when is_userinfo_char(c),
    do: userinfo_length(rest, length + 1)

  defp userinfo_length(<<?@, _::binary>>, length), do: length
  defp userinfo_length(_, _), do: 0

  # Length of the leading run of characters other than ';' and '?'.
  defp host_part_length(<<c, rest::binary>>, length) when c != ?; and c != ??,
    do: host_part_length(rest, length + 1)

  defp host_part_length(_, length), do: length

  # Length of the leading run of characters other than `char`.
  defp length_until(<<char, _::binary>>, char, length), do: length
  defp length_until(<<_, rest::binary>>, char, length), do: length_until(rest, char, length + 1)
  defp length_until(<<>>, _char, length), do: length

  defp split_tail(_scheme, _rest, 0), do: :error

  defp split_tail(scheme, rest, authority_length) do
    <<authority::binary-size(^authority_length), tail::binary>> = rest

    case length_until(tail, ??, 0) do
      length when length == byte_size(tail) ->
        {scheme, authority, empty_to_nil(tail), nil}

      length ->
        <<parameters::binary-size(^length), headers::binary>> = tail
        headers = binary_part(headers, 0, length_until(headers, ?\n, 0))
        {scheme, authority, empty_to_nil(parameters), headers}
    end
  end

  defp empty_to_nil(""), do: nil
  defp empty_to_nil(string), do: string

  defp downcase_scheme("sip"), do: "sip"
  defp downcase_scheme("sips"), do: "sips"
  defp downcase_scheme("tel"), do: "tel"
  defp downcase_scheme(scheme), do: String.downcase(scheme)

  # Split an authority into its userinfo, host and port parts.
  defp split_authority(authority) do
    {userinfo, hostport} =
      case last_at(authority, 0, nil) do
        nil ->
          {nil, authority}

        position ->
          <<userinfo::binary-size(^position), ?@, hostport::binary>> = authority
          {empty_to_nil(userinfo), hostport}
      end

    {host, rest} = split_host(hostport)

    host = if host != "", do: trim_brackets(host)

    {userinfo, host, split_port(rest)}
  end

  # Same as String.trim_leading(host, "[") |> String.trim_trailing("]"),
  # skipping both calls in the common case.
  defp trim_brackets(<<?[, _::binary>> = host),
    do: host |> String.trim_leading("[") |> String.trim_trailing("]")

  defp trim_brackets(host) do
    if :binary.last(host) == ?], do: String.trim_trailing(host, "]"), else: host
  end

  # Position of the last '@' before the first newline, or nil.
  defp last_at(<<?@, rest::binary>>, position, _last),
    do: last_at(rest, position + 1, position)

  defp last_at(<<?\n, _::binary>>, _position, last), do: last
  defp last_at(<<_, rest::binary>>, position, last), do: last_at(rest, position + 1, last)
  defp last_at(<<>>, _position, last), do: last

  defp split_host(<<?[, rest::binary>> = hostport) do
    case ipv6_length(rest, 0) do
      nil ->
        split_plain_host(hostport)

      length ->
        <<host::binary-size(^length + 2), rest::binary>> = hostport
        {host, rest}
    end
  end

  defp split_host(hostport), do: split_plain_host(hostport)

  defp split_plain_host(hostport) do
    length = length_until(hostport, ?:, 0)
    <<host::binary-size(^length), rest::binary>> = hostport
    {host, rest}
  end

  defp ipv6_length(<<?], _::binary>>, length), do: length

  defp ipv6_length(<<c, rest::binary>>, length) when is_ipv6_char(c),
    do: ipv6_length(rest, length + 1)

  defp ipv6_length(_, _), do: nil

  defp split_port(<<?:, rest::binary>>) do
    case digits_length(rest, 0) do
      0 -> nil
      length -> String.to_integer(binary_part(rest, 0, length))
    end
  end

  defp split_port(_), do: nil

  defp digits_length(<<c, rest::binary>>, length) when c in ?0..?9,
    do: digits_length(rest, length + 1)

  defp digits_length(_, length), do: length

  @doc """
  Returns the string representation of the given `Sippet.URI` struct.

  ## Examples

      iex> Sippet.URI.to_string(Sippet.URI.parse!("sip:foo@bar.com"))
      "sip:foo@bar.com"
      iex> Sippet.URI.to_string(%URI{scheme: "foo", host: "bar.baz"})
      "foo:bar.baz"

  """
  @spec to_string(t) :: binary
  defdelegate to_string(uri), to: String.Chars.Sippet.URI

  @doc """
  Returns the iodata representation of the given `Sippet.URI` struct.

  Same bytes as `to_string/1`, without building intermediate binaries.

  ## Examples

      iex> Sippet.URI.to_iodata(Sippet.URI.parse!("sip:foo@[::1]:5070;lr")) |> IO.iodata_to_binary()
      "sip:foo@[::1]:5070;lr"

  """
  @spec to_iodata(t) :: iodata
  def to_iodata(%{scheme: scheme, port: port, parameters: parameters, headers: headers} = uri) do
    # The default port of the scheme is omitted.
    port = if scheme && default_port(scheme) === port, do: nil, else: port

    [
      if(scheme, do: [scheme, ?:], else: ""),
      authority_iodata(uri, port),
      parameters || "",
      headers || ""
    ]
  end

  # Same as String.contains?(host, ":"), which compiles a pattern on each call.
  defp has_colon?(<<?:, _::binary>>), do: true
  defp has_colon?(<<_, rest::binary>>), do: has_colon?(rest)
  defp has_colon?(<<>>), do: false

  defp authority_iodata(%{host: nil, authority: authority}, _port), do: authority || ""

  defp authority_iodata(%{host: host, userinfo: userinfo}, port) do
    [
      if(userinfo, do: [userinfo, ?@], else: ""),
      # According to the grammar at
      # https://tools.ietf.org/html/rfc3986#appendix-A, a "host" can have a
      # colon in it only if it's an IPv6 or "IPvFuture" address), so if there's
      # a colon in the host we can safely surround it with [].
      if(has_colon?(host), do: [?[, host, ?]], else: host),
      if(port, do: [?:, Integer.to_string(port)], else: "")
    ]
  end

  @doc """
  Checks whether two SIP-URIs are equivalent.

  This function follows the RFC 3261 rules specified in section 19.1.4.

  ## Examples

      iex> a = Sippet.URI.parse!("sip:%61lice@atlanta.com;transport=TCP")
      iex> b = Sippet.URI.parse!("sip:alice@atlanta.com;transport=tcp")
      iex> Sippet.URI.equivalent(a, b)
      true

  """
  @spec equivalent(t, t) :: boolean
  def equivalent(a, b) do
    quite_similar(a, b) and
      authority_hostport(a.authority) == authority_hostport(b.authority)
  end

  defp quite_similar(a, b, default_parameters \\ %{}) do
    String.downcase(a.scheme) == String.downcase(b.scheme) and
      ((a.userinfo == nil and b.userinfo == nil) or
         (a.userinfo != nil and b.userinfo != nil and
            percent_unescape(a.userinfo) == percent_unescape(b.userinfo)) or
         false) and
      String.downcase(a.host) == String.downcase(b.host) and
      a.port == b.port and
      equivalent_parameters(
        decode_parameters(a.parameters),
        decode_parameters(b.parameters),
        default_parameters
      ) and
      equivalent_headers(
        decode_headers(a.headers),
        decode_headers(b.headers)
      )
  end

  defp authority_hostport(authority) do
    hostport =
      case String.split(authority, "@", parts: 2) do
        [_userinfo, hostport] -> hostport
        [hostport] -> hostport
      end

    String.downcase(hostport)
  end

  defp downcase_keys(map) when is_map(map) do
    for {k, v} <- Map.to_list(map) do
      {String.downcase(k), v}
    end
    |> Map.new()
  end

  defp map_zip(a, b, defaults \\ %{}) when is_map(a) and is_map(b) do
    a = downcase_keys(a)
    b = downcase_keys(b)

    for {k, v1} <- Map.to_list(a) do
      {k, {v1, Map.get(b, k, Map.get(defaults, k, nil))}}
    end ++
      for {k, v2} <- Map.to_list(b), not Map.has_key?(a, k) do
        {k, {Map.get(defaults, k, nil), v2}}
      end
  end

  defp equivalent_parameters(a, b, defaults)
       when is_map(a) and is_map(b) do
    map_zip(a, b, defaults)
    |> Enum.reduce_while(
      true,
      fn {k, {v1, v2}}, _ ->
        cond do
          v1 == nil and v2 == nil ->
            {:cont, true}

          v1 == nil or v2 == nil ->
            if k in ["user", "ttl", "method", "maddr", "transport"] do
              {:halt, false}
            else
              {:cont, true}
            end

          String.downcase(v1) == String.downcase(v2) ->
            {:cont, true}

          true ->
            {:halt, false}
        end
      end
    )
  end

  defp equivalent_headers(a, b) when is_map(a) and is_map(b) do
    map_zip(a, b)
    |> Enum.reduce_while(
      true,
      fn {_, {v1, v2}}, _ ->
        cond do
          v1 == nil and v2 == nil ->
            {:cont, true}

          v1 == nil or v2 == nil ->
            {:halt, false}

          String.downcase(v1) == String.downcase(v2) ->
            {:cont, true}

          true ->
            {:halt, false}
        end
      end
    )
  end

  @doc """
  Checks whether two SIP-URIs are equivalent, but using more lazy rules.

  ## Examples

      iex> a = Sippet.URI.parse!("sip:atlanta.com;transport=UDP")
      iex> b = Sippet.URI.parse!("sip:atlanta.com:5060")
      iex> Sippet.URI.lazy_equivalent(a, b)
      true

  """
  @spec lazy_equivalent(t, t) :: boolean
  def lazy_equivalent(a, b) do
    quite_similar(
      a,
      b,
      if String.downcase(a.scheme) == "sip" do
        %{"transport" => "udp"}
      else
        %{"transport" => "tls"}
      end
    )
  end
end

defimpl String.Chars, for: Sippet.URI do
  def to_string(uri), do: uri |> Sippet.URI.to_iodata() |> IO.iodata_to_binary()
end
