package app.omux.android;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;

public class PairingCompatibility {
    public static void main(String[] args) throws Exception {
        var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        for (String line; (line = input.readLine()) != null;) {
            String[] fields = line.split("\t", 2);
            String expected = fields[0];
            String link = fields[1];
            Pairing pairing;
            try {
                pairing = Pairing.parse(link);
            } catch (IllegalArgumentException error) {
                if (expected.equals("reject")) continue;
                throw error;
            }
            if (expected.equals("reject") || !pairing.host().equals("mac-host.example") || pairing.port() != 9876
                    || pairing.invitation() != expected.equals("invitation") || !pairing.link().equals(link)) {
                throw new AssertionError("Unexpected result for pairing fixture: " + expected);
            }
        }
    }
}
