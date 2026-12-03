import express from "express";

const app = express();

const BASE_URL = "/api/v1";
const apiUrl = (route: string) => BASE_URL + route;

app.get(apiUrl("/iam-role"), (_req, res) => {
  res.json({ hello: "world" });
});

const port = process.env["PORT"] || 3000;

app.listen(port, () => {
  console.log(`Server started on port: ${port}`);
});
