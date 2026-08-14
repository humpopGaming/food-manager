// Thin proxy Lambda for the "Food Manager" Alexa skill. All actual shopping-list
// logic lives in FoodManager.Api's AlexaController — this function only exists
// because Alexa's platform failed to reach that HTTPS endpoint directly (cause
// undiagnosed, ticket open with Amazon), and Lambda is Alexa's recommended/most
// reliable hosting path. It forwards the SkillRequest event verbatim and returns
// the SkillResponse verbatim, unchanged.

const API_BASE_URL = process.env.API_BASE_URL ?? "https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net";

export const handler = async (event) => {
  const response = await fetch(`${API_BASE_URL}/api/alexa`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(event),
  });

  if (!response.ok) {
    throw new Error(`FoodManager.Api returned HTTP ${response.status}`);
  }

  return response.json();
};
