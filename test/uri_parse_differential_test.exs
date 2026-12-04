defmodule Sippet.URI.RegexReference do
  # Verbatim copy of the regex-based `Sippet.URI.parse/1` and
  # `split_authority/1` that preceded the binary-matching implementation.
  # Used only as a differential reference in tests.

  def parse(string) when is_binary(string) do
    regex =
      if Regex.match?(~r/^sips?:/i, string) do
        # RFC 3261 allows semicolons and question marks in SIP userinfo.
        ~r{^((sips?):)((?:[a-z0-9_.!~*'()%&=$+,;?/:#-]+@)?[^;?]+)([^?]*)(\?.*)?}i
      else
        ~r{^(([^:;?]+):)([^;?]+)([^?]*)(\?.*)?}
      end

    parts = nillify(Regex.run(regex, string))

    case parts do
      {:error, reason} ->
        {:error, reason}

      _otherwise ->
        destructure [_, _, scheme, authority, parameters, headers], parts
        {userinfo, host, port} = split_authority(authority)

        scheme = scheme && String.downcase(scheme)
        port = port || (scheme && Sippet.URI.default_port(scheme))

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
    end
  end

  # Split an authority into its userinfo, host and port parts.
  defp split_authority(string) do
    components = Regex.run(~r/(^(.*)@)?(\[[a-zA-Z0-9:.]*\]|[^:]*)(:(\d*))?/, string || "")

    destructure [_, _, userinfo, host, _, port], nillify(components)
    host = if host, do: host |> String.trim_leading("[") |> String.trim_trailing("]")
    port = if port, do: String.to_integer(port)

    {userinfo, host, port}
  end

  # Regex.run returns empty strings sometimes. We want
  # to replace those with nil for consistency.
  defp nillify(nil), do: {:error, :invalid}

  defp nillify(list) do
    for string <- list do
      if byte_size(string) > 0, do: string
    end
  end
end

defmodule Sippet.URI.ParseDifferentialTest do
  use ExUnit.Case, async: true

  alias Sippet.URI.RegexReference

  @corpus [
    # schemes and case variants
    "sip:alice@atlanta.com",
    "sips:alice@atlanta.com",
    "SIP:alice@atlanta.com",
    "Sips:alice@atlanta.com",
    "SIPS:ALICE@ATLANTA.COM",
    "sIp:alice@atlanta.com",
    "sipS:alice@atlanta.com",
    "tel:+6669001694",
    "TEL:+6669001694",
    "Tel:+1-201-555-0123;phone-context=example.com",
    "urn:uuid:f81d4fae-7dec-11d0-a765-00a0c91e6bf6",
    "urn:service:sos",
    "URN:Service:SOS",
    "mailto:alice@example.com",
    "mailto:alice@example.com?subject=hi",
    "sipx:alice@atlanta.com",
    "sip",
    "sips",
    "sip;x:y",
    # userinfo with special characters
    "sip:a;b@host",
    "sip:a?b@host",
    "sip:a/b@host",
    "sip:a:b@host",
    "sip:a#b@host",
    "sip:a&b@host",
    "sip:a=b@host",
    "sip:a+b@host",
    "sip:a$b@host",
    "sip:a,b@host",
    "sip:a%20b@host",
    "sip:a!b@host",
    "sip:a~b@host",
    "sip:a*b@host",
    "sip:a'b@host",
    "sip:a(b)@host",
    "sip:alice:secretword@atlanta.com;transport=tcp",
    "sip:;@host",
    "sip:?@host",
    "sip:a;b@;x",
    "sip:a?b@?x",
    "sip:a b@host",
    "sip:a<b@host",
    "sip:a[b@host",
    "sip:a\"b@host",
    # multiple '@'
    "sip:a@b@c",
    "sip:a@b@c:5060;lr",
    "sip:a@@c",
    "sip:@@",
    "sip:a@b;x@y",
    "sip:a@b?x@y",
    "sips:a;b@c@d",
    "foo:a@b@c:1",
    # no user
    "sip:atlanta.com",
    "sip:atlanta.com;transport=tcp",
    "sip:100.201.6.159:5100",
    "sip:10.0.0.1",
    "sips:10.0.0.1:5061;transport=tls",
    # IPv6
    "sip:[::1]",
    "sip:[::1]:5060",
    "sip:[fd00::1]:5062",
    "sip:alice@[fd00::1]:5062;transport=tcp",
    "sip:[fd00::1",
    "sip:[fd00::1]x:5",
    "sip:[fd00::zz%1]:5",
    "sip:[]",
    "sip:[]:5",
    "sip:[[x]]",
    "sip:alice@[2001:db8::10]",
    # ports
    "sip:host:",
    "sip:host:5060",
    "sip:host:0",
    "sip:host:99999999999999999999999999999",
    "sip:host:5x",
    "sip:host:x",
    "sip:host:5:6",
    "sip:user@host:",
    "sip:user@:5060",
    "sip::5060",
    # params and headers
    "sip:user@host;transport=FOO",
    "sip:user@host?Call-Info=%3Chttp://www.foo.com%3E&Subject=foo",
    "sip:user@host;transport=tcp;lr?Subject=foo&Priority=urgent",
    "sip:user@host;;?",
    "sip:user@host?",
    "sip:user@host;",
    "sip:user@host;a?b?c;d",
    "sip:biloxi.com;transport=tcp;method=REGISTER?to=sip:bob%40biloxi.com",
    # degenerate input
    "",
    "sip:",
    "sips:",
    ":",
    "::",
    ":foo",
    "sip:@",
    "sip:@host",
    "sip:;",
    "sip:?",
    "a:",
    "a:;",
    "a:b",
    "a;b:c",
    "a?b:c",
    " ",
    " sip:alice@host",
    "sip: alice@host",
    "sip:alice@host ",
    "sip:alice @ host",
    "\tsip:alice@host",
    # non-ASCII and invalid UTF-8
    "sip:josé@host",
    "sip:alice@hôst.example",
    "sïp:alice@host",
    "ßip:alice@host",
    "sip:\xC3\xA9@host",
    "sip:\xFF@host",
    "\xFF:\xFE",
    "sip:Ä@host",
    # embedded CR/LF
    "sip:alice@host\r\n",
    "sip:alice@host\n;lr",
    "sip:alice\n@host",
    "sip:a@b\n@c",
    "sip:a\n@b@c",
    "sip:host?x\ny",
    "sip:host?x\r\ny",
    "sip:host;a\nb?c",
    "sip:\n",
    "sip:\n@x",
    "\nsip:host",
    "x\n:y",
    "sip:[::1]\n:5",
    "sip:host:5\n6",
    # IMS
    "sip:+123;phone-context=ims.example@host;user=phone",
    "sip:+6669001694;phone-context=ims.mnc001.mcc001.3gppnetwork.org@ims.mnc001.mcc001.3gppnetwork.org;user=phone",
    "sip:001010000001694@ims.mnc001.mcc001.3gppnetwork.org;transport=udp",
    "sip:9hPALggU4k7z6tGm@scscf.node1.site1.ims.mnc001.mcc001.3gppnetwork.org;lr",
    "sip:001010000001694@100.201.6.159:5100;transport=udp",
    "sip:pcscf.ims.mnc001.mcc001.3gppnetwork.org:5060;lr",
    "sip:orig@scscf.ims.mnc001.mcc001.3gppnetwork.org:6060;lr",
    "tel:+6669001694",
    "sip:100.201.6.159:5100",
    "urn:uuid:00000000-0000-1000-8000-000000000001",
    "urn:gsma:imei:35209900-176148-1"
  ]

  # Alphabet weighted toward the characters that matter to the parser.
  @significant ~c"sipS:@;?[].0123456789az%\n"
  @others [?P, ?I, ?\r, ?\s, ?\t, ?/, ?#, ?&, ?=, ?+, ?$, ?,, ?!, ?~, ?*, ?', ?(, ?)] ++
            [?-, ?_, ?<, ?>, ?", ?E, ?x, ?f, ?d, 0, 0xC3, 0xA9, 0xFF]
  @alphabet List.to_tuple(@significant ++ @significant ++ @significant ++ @others)

  @prefixes List.to_tuple([
              "",
              "",
              "sip:",
              "sip:",
              "SIP:",
              "sips:",
              "SiPs:",
              "sip",
              "tel:",
              "urn:",
              "sip:user@",
              "sip:[",
              "sip:a@[",
              "s",
              "sips",
              "x:",
              ":"
            ])

  @random_cases 200_000

  defp outcome(fun, string) do
    {:returned, fun.(string)}
  rescue
    exception -> {:raised, exception.__struct__}
  end

  defp mismatches(strings) do
    Enum.flat_map(strings, fn string ->
      expected = outcome(&RegexReference.parse/1, string)
      actual = outcome(&Sippet.URI.parse/1, string)
      if expected == actual, do: [], else: [{string, expected: expected, actual: actual}]
    end)
  end

  defp random_string do
    prefix = elem(@prefixes, :rand.uniform(tuple_size(@prefixes)) - 1)
    length = :rand.uniform(25) - 1

    body =
      for _ <- 1..length//1, into: "" do
        <<elem(@alphabet, :rand.uniform(tuple_size(@alphabet)) - 1)>>
      end

    prefix <> body
  end

  test "corpus results are identical to the regex implementation" do
    assert length(@corpus) >= 60
    assert mismatches(@corpus) == []
  end

  @tag timeout: :infinity
  test "random results are identical to the regex implementation" do
    :rand.seed(:exsss, {1, 2, 3})
    strings = for _ <- 1..@random_cases, do: random_string()

    assert length(strings) == @random_cases
    assert strings |> mismatches() |> Enum.take(10) == []
  end
end
